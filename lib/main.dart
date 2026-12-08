import 'dart:async';

// Miuix 1.4.0's editor still uses Flutter's legacy Material ancestor.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as legacy show Material, MaterialType;
import 'package:flutter_miuix/miuix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog.dart';
import 'charts.dart';
import 'discovery.dart';
import 'miuix_controls.dart';
import 'playback.dart';
import 'recommendations.dart';
import 'topics.dart';
import 'transcript_library.dart';
import 'transcript_panel.dart';
import 'user_library.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final catalog = Catalog();
  final preferences = SharedPreferencesAsync();
  final library = UserLibrary(preferences);
  await library.restore();
  final playback = await initializePlayback(
    catalog,
    onEffectiveListening: library.recordEffective,
  );
  runApp(
    PodcastApp(
      catalog: catalog,
      playback: playback,
      library: library,
      charts: ChartRepository(
        fetch: catalog.fetchChart,
        readCache: preferences.getString,
        writeCache: preferences.setString,
      ),
    ),
  );
}

class PodcastApp extends StatefulWidget {
  const PodcastApp({
    super.key,
    required this.catalog,
    required this.playback,
    this.transcripts,
    this.library,
    this.charts,
  });
  final Catalog catalog;
  final Playback playback;
  final TranscriptLibrary? transcripts;
  final UserLibrary? library;
  final ChartRepository? charts;

  @override
  State<PodcastApp> createState() => _PodcastAppState();
}

class _PodcastAppState extends State<PodcastApp> with WidgetsBindingObserver {
  ThemeMode _mode = ThemeMode.system;
  late final _library = widget.library ?? UserLibrary();
  late final _transcripts =
      widget.transcripts ?? TranscriptLibrary(catalog: widget.catalog);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.library == null) _library.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(widget.playback.flush());
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '拾音播客',
    debugShowCheckedModeBanner: false,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    themeMode: _mode,
    theme: shiyinPlatformTheme(Brightness.light),
    darkTheme: shiyinPlatformTheme(Brightness.dark),
    builder: (context, child) => MiuixTheme(
      data: shiyinTheme(
        Theme.of(context).brightness,
        bold: MediaQuery.boldTextOf(context),
      ),
      child: child!,
    ),
    home: _Home(
      catalog: widget.catalog,
      playback: widget.playback,
      transcripts: _transcripts,
      library: _library,
      charts: widget.charts,
      changeTheme: () => setState(
        () => _mode = switch (_mode) {
          ThemeMode.system => ThemeMode.light,
          ThemeMode.light => ThemeMode.dark,
          ThemeMode.dark => ThemeMode.system,
        },
      ),
    ),
  );
}

class _Home extends StatefulWidget {
  const _Home({
    required this.catalog,
    required this.playback,
    required this.transcripts,
    required this.library,
    required this.charts,
    required this.changeTheme,
  });
  final Catalog catalog;
  final Playback playback;
  final TranscriptLibrary transcripts;
  final UserLibrary library;
  final ChartRepository? charts;
  final VoidCallback changeTheme;

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  int _tab = 0;
  Future<Podcast> Function()? _showRequest;
  Future<Podcast>? _show;
  PodcastTopic? _showTopic;
  int? _showAppleId;
  late final _discovery = DiscoveryController(widget.charts);
  final _searchField = TextEditingController();
  final _rssField = TextEditingController();
  SearchResult? _results;
  SearchCancellation? _searchCancellation;
  bool _searching = false;
  String? _searchError;
  int _searchRevision = 0;

  @override
  void dispose() {
    _searchCancellation?.cancel();
    _discovery.dispose();
    _searchField.dispose();
    _rssField.dispose();
    super.dispose();
  }

  void _loadShow(String url, {PodcastTopic? topic, int? appleId}) => _enterShow(
    () => widget.catalog.load(url),
    topic: topic,
    appleId: appleId,
  );

  void _openPick(DiscoveryPick pick) {
    final feed = pick.feed;
    if (feed != null) {
      _loadShow(feed.toString(), topic: pick.topic, appleId: pick.appleId);
      return;
    }
    _enterShow(
      () async {
        final entry = await widget.catalog.lookupPodcast(
          pick.appleId!,
          pick.region!,
        );
        return widget.catalog.load(entry.feed.toString());
      },
      topic: pick.topic,
      appleId: pick.appleId,
    );
  }

  void _enterShow(
    Future<Podcast> Function() request, {
    PodcastTopic? topic,
    int? appleId,
  }) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _showRequest = request;
      _showTopic = topic;
      _showAppleId = appleId;
      _show = request();
    });
  }

  void _closeShow() => setState(() {
    _showRequest = null;
    _show = null;
  });

  Future<void> _search() async {
    final term = _searchField.text.trim();
    if (term.isEmpty) return;
    if (term.length > 150) {
      setState(() => _searchError = '节目名称最多输入 150 个字符。');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _searchCancellation?.cancel();
    final cancellation = _searchCancellation = SearchCancellation();
    final revision = ++_searchRevision;
    setState(() {
      _searching = true;
      _searchError = null;
      _results = null;
    });
    try {
      final results = await widget.catalog.search(
        term,
        cancellation: cancellation,
      );
      if (!mounted || revision != _searchRevision) return;
      setState(() => _results = results);
    } on SearchCancelled {
      return;
    } on Object catch (error) {
      if (!mounted || revision != _searchRevision) return;
      setState(() => _searchError = _message(error));
    } finally {
      if (mounted && revision == _searchRevision) {
        setState(() => _searching = false);
      }
    }
  }

  void _nav(int tab) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _showRequest = null;
      _show = null;
      _tab = tab;
    });
  }

  void _openPlayer() {
    if (widget.playback.episode == null) return;
    unawaited(
      Navigator.of(context).push<void>(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 290),
          reverseTransitionDuration: const Duration(milliseconds: 230),
          pageBuilder: (_, _, _) => _NowPlaying(
            playback: widget.playback,
            transcripts: widget.transcripts,
            library: widget.library,
          ),
          transitionsBuilder: (context, animation, _, child) =>
              MediaQuery.disableAnimationsOf(context)
              ? child
              : SlideTransition(
                  position:
                      Tween(begin: const Offset(0, 0.16), end: Offset.zero)
                          .chain(CurveTween(curve: Curves.easeOutCubic))
                          .animate(animation),
                  child: FadeTransition(opacity: animation, child: child),
                ),
        ),
      ),
    );
  }

  void _playEpisode(Episode item) {
    unawaited(widget.playback.select(item));
    _openPlayer();
  }

  @override
  Widget build(BuildContext context) {
    final c = MiuixTheme.of(context).colors;
    const tabs = [
      (
        label: '发现',
        icon: Icons.explore_outlined,
        active: Icons.explore_rounded,
      ),
      (label: '搜索', icon: Icons.search_rounded, active: Icons.search_rounded),
      (
        label: '我的',
        icon: Icons.headphones_outlined,
        active: Icons.headphones_rounded,
      ),
    ];
    return PopScope(
      canPop: _showRequest == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _showRequest != null) _closeShow();
      },
      child: Scaffold(
        body: MiuixScaffold(
          topBar: MiuixSmallTopAppBar(
            title: '拾音播客',
            navigationIcon: _showRequest == null
                ? Padding(
                    padding: const EdgeInsets.all(8),
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: c.primary,
                        shape: const MiuixSquircleBorder(cornerRadius: 12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(7),
                        child: Icon(
                          Icons.graphic_eq_rounded,
                          color: c.onPrimary,
                          size: 20,
                        ),
                      ),
                    ),
                  )
                : PodcastIconButton(
                    label: '返回节目来源',
                    onPressed: _closeShow,
                    child: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      size: 20,
                    ),
                  ),
            actions: [
              PodcastIconButton(
                label: '切换浅色、深色或跟随系统',
                onPressed: widget.changeTheme,
                child: const Icon(Icons.brightness_6_outlined, size: 22),
              ),
            ],
          ),
          bottomBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _MiniPlayer(playback: widget.playback, onOpen: _openPlayer),
              MiuixNavigationBar(
                color: c.surfaceContainer,
                children: [
                  for (final (index, tab) in tabs.indexed)
                    MiuixNavigationBarItem(
                      selected: index == _tab,
                      onPressed: () => _nav(index),
                      icon: Icon(
                        index == _tab ? tab.active : tab.icon,
                        color: index == _tab
                            ? c.primary
                            : c.onSurfaceVariantSummary,
                      ),
                      label: tab.label,
                      labelWidget: MiuixText(
                        tab.label,
                        fontSize: 12,
                        fontWeight: index == _tab
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: index == _tab
                            ? c.primary
                            : c.onSurfaceVariantSummary,
                      ),
                    ),
                ],
              ),
            ],
          ),
          content: (padding) => Padding(
            padding: padding,
            child: _showRequest != null
                ? ListenableBuilder(
                    listenable: widget.library,
                    builder: (_, _) => _showBody(),
                  )
                : switch (_tab) {
                    0 => _discover(),
                    1 => _searchPage(),
                    _ => _library(),
                  },
          ),
        ),
      ),
    );
  }

  Widget _discover() {
    final c = MiuixTheme.of(context).colors;
    return DiscoveryPage(
      controller: _discovery,
      library: widget.library,
      onOpen: _openPick,
      onImport: () => _nav(1),
      hero: MiuixCard(
        cornerRadius: 24,
        insideMargin: const EdgeInsets.all(16),
        onPressed: () => _openPick(editorialPicks.first),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ClipPath(
              clipper: ShapeBorderClipper(
                shape: MiuixSquircleBorder(cornerRadius: 20),
              ),
              child: SizedBox(
                width: double.infinity,
                height: 158,
                child: ColoredBox(
                  color: Color(0xff493447),
                  child: ExcludeSemantics(
                    child: CustomPaint(painter: _RecordArtwork()),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 13),
            MiuixText('编辑精选', fontSize: 13, color: c.onSurfaceVariantSummary),
            const SizedBox(height: 4),
            const MiuixText(
              'Round Table China',
              fontSize: 25,
              fontWeight: FontWeight.w700,
            ),
            const SizedBox(height: 3),
            MiuixText('China Plus', color: c.onSurfaceVariantSummary),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: MiuixText(
                    '浏览单集',
                    color: c.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Icon(Icons.chevron_right, color: c.primary),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _searchPage() {
    final response = _results;
    final results = response?.links;
    return ListView(
      key: const PageStorageKey('search'),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      children: [
        const _Heading('搜索'),
        const SizedBox(height: 5),
        const Text('中国大陆区 + 国际'),
        const SizedBox(height: 10),
        _field(
          controller: _searchField,
          label: '节目名称',
          icon: Icons.search_rounded,
          action: '搜索节目',
          submit: _search,
        ),
        const SizedBox(height: 13),
        _field(
          controller: _rssField,
          label: '导入 RSS',
          icon: Icons.link_rounded,
          action: '导入节目',
          submit: () {
            final url = _rssField.text.length > 2048
                ? null
                : httpsUrl(_rssField.text);
            if (url == null) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('请输入公开的 HTTPS RSS 地址。')),
              );
            } else {
              _loadShow(url.toString());
            }
          },
          url: true,
        ),
        const SizedBox(height: 18),
        if (_searching)
          Semantics(
            label: '正在搜索节目',
            child: const MiuixLinearProgressIndicator(),
          ),
        if (_searchError case final error?) _Message(error, retry: _search),
        if (response?.unavailable case final unavailable?
            when unavailable.isNotEmpty)
          _Message('${unavailable.single.label}暂时不可用，已显示另一区结果。'),
        if (results != null && results.isEmpty)
          const _Message('当前目录没有返回可导入的节目。可以试试其他关键词，或粘贴发布者的 RSS。'),
        if (results != null && results.isNotEmpty) ...[
          const MiuixText('搜索结果', fontSize: 19, fontWeight: FontWeight.w700),
          const SizedBox(height: 8),
          MiuixCard(
            child: Column(
              children: [
                for (final (index, result) in results.indexed) ...[
                  if (index != 0) const MiuixHorizontalDivider(),
                  MiuixBasicComponent(
                    startAction: const _Cover(label: '♪', size: 42),
                    title: result.title,
                    summary: result.author.isEmpty ? null : result.author,
                    endActions: const [Icon(Icons.chevron_right)],
                    onClick: () => _loadShow(
                      result.feed.toString(),
                      topic: result.topic,
                      appleId: result.appleId,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    required String action,
    required VoidCallback submit,
    bool url = false,
  }) => MiuixCard(
    insideMargin: const EdgeInsets.all(5),
    // ignore: deprecated_member_use
    child: MaterialUiCompatibilityBridge(
      child: legacy.Material(
        type: legacy.MaterialType.transparency,
        child: MiuixTextField(
          controller: controller,
          label: label,
          singleLine: true,
          keyboardType: url ? TextInputType.url : TextInputType.text,
          textInputAction: url ? TextInputAction.go : TextInputAction.search,
          leadingIcon: Icon(icon, size: 21),
          trailingIcon: PodcastIconButton(
            label: action,
            onPressed: submit,
            child: const Icon(Icons.arrow_forward_rounded, size: 22),
          ),
          onSubmitted: (_) => submit(),
        ),
      ),
    ),
  );

  Widget _library() => ListenableBuilder(
    listenable: Listenable.merge([widget.playback, widget.library]),
    builder: (context, _) {
      final library = widget.library;
      final resume = widget.playback.resumable;
      final interests = library.interests;
      return ListView(
        key: const PageStorageKey('library'),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        children: [
          const _Heading('我的'),
          if (library.saveFailed) const _Message('改动目前只保留在本次启动中，请稍后再试。'),
          const SizedBox(height: 14),
          const _LibraryHeading('继续收听'),
          if (resume.isEmpty)
            const _Message('有播放进度的未听完单集会显示在这里。')
          else
            for (final point in resume)
              _EpisodeRow(
                item: point.episode,
                onOpen: () => _playEpisode(point.episode),
                detail:
                    '${point.episode.show} · 已听 ${formatPlaybackTime(point.position)}',
              ),
          const SizedBox(height: 14),
          const _LibraryHeading('关注的节目'),
          if (library.follows.isEmpty)
            const _Message('可在节目详情关注节目。')
          else
            MiuixCard(
              child: Column(
                children: [
                  for (final (index, item) in library.follows.indexed) ...[
                    if (index != 0) const MiuixHorizontalDivider(),
                    MiuixBasicComponent(
                      title: item.title,
                      summary: [
                        item.author,
                        item.topic?.label ?? '',
                      ].where((value) => value.isNotEmpty).join(' · '),
                      endActions: [
                        PodcastIconButton(
                          label: '取消关注 ${item.title}',
                          onPressed: () => library.toggleFollow(item),
                          child: const Icon(Icons.check_circle_outline_rounded),
                        ),
                      ],
                      onClick: () => _loadShow(
                        item.feed.toString(),
                        topic: item.topic,
                        appleId: item.appleId,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 14),
          const _LibraryHeading('收藏的单集'),
          if (library.favorites.isEmpty)
            const _Message('可在单集列表或播放器收藏单集。')
          else
            for (final item in library.favorites)
              _EpisodeRow(
                item: item,
                onOpen: () => _playEpisode(item),
                detail: item.show,
                library: library,
              ),
          const SizedBox(height: 14),
          const _LibraryHeading('本地兴趣与推荐'),
          if (interests.isEmpty)
            const _Message('在发现页浏览分类并添加兴趣。')
          else
            MiuixCard(
              child: Column(
                children: [
                  for (final (index, topic) in interests.indexed) ...[
                    if (index != 0) const MiuixHorizontalDivider(),
                    MiuixBasicComponent(
                      title: topic.label,
                      endActions: const [
                        Icon(Icons.remove_circle_outline_rounded),
                      ],
                      onClickLabel: '取消「${topic.label}」兴趣',
                      onClick: () => library.toggleInterest(topic),
                    ),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 8),
          MiuixCard(
            child: Column(
              children: [
                MiuixSwitchPreference(
                  title: '使用收听偏好',
                  summary: '本机实际收听满 30 秒的单集会影响同分类推荐。关闭后暂停采集并停用该信号。',
                  value: library.useListening,
                  onChanged: library.setUseListening,
                ),
                if (library.hasListeningSignals) ...[
                  const MiuixHorizontalDivider(),
                  MiuixBasicComponent(
                    title: '清除收听偏好',
                    summary: '继续收听进度独立保存。',
                    onClick: library.clearListening,
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    },
  );

  Widget _showBody() => FutureBuilder<Podcast>(
    future: _show,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return Center(
          child: Semantics(
            label: '正在读取节目',
            child: const MiuixCircularProgressIndicator(),
          ),
        );
      }
      if (snapshot.hasError) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: _Message(
            _message(snapshot.error!),
            retry: () => _enterShow(
              _showRequest!,
              topic: _showTopic,
              appleId: _showAppleId,
            ),
          ),
        );
      }
      final show = snapshot.requireData;
      final topic = show.topic ?? _showTopic;
      final follow = FollowedShow(
        title: show.title,
        author: show.author,
        feed: show.feed,
        appleId: _showAppleId,
        topic: topic,
      );
      final followed = widget.library.followsFeed(show.feed);
      final colors = Theme.of(context).colorScheme;
      return ListView.builder(
        key: ValueKey(show.feed),
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
        itemCount: show.episodes.length + 1,
        itemBuilder: (context, index) {
          if (index > 0) {
            final item = show.episodes[index - 1].tagged(topic);
            return _EpisodeRow(
              item: item,
              onOpen: () => _playEpisode(item),
              library: widget.library,
            );
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MiuixCard(
                  cornerRadius: 23,
                  insideMargin: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _Cover(url: show.art, label: show.title, size: 96),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _Heading(show.title, compact: true),
                                if (show.author.isNotEmpty)
                                  MiuixText(
                                    show.author,
                                    color: colors.onSurfaceVariant,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 11),
                      MiuixButton(
                        onPressed: () => widget.library.toggleFollow(follow),
                        minHeight: 44,
                        minWidth: 0,
                        child: Text(followed ? '取消关注节目' : '关注节目'),
                      ),
                      if (show.description.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: MiuixText(
                            show.description,
                            maxLines: 5,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                MiuixText(
                  '单集 · ${show.episodes.length}',
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

class _LibraryHeading extends StatelessWidget {
  const _LibraryHeading(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      header: true,
      child: MiuixText(title, fontSize: 20, fontWeight: FontWeight.w700),
    ),
  );
}

class _FavoriteButton extends StatelessWidget {
  const _FavoriteButton({
    required this.library,
    required this.item,
    this.includeTitle = true,
  });
  final UserLibrary library;
  final Episode item;
  final bool includeTitle;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final saved = library.isFavorite(item.id);
      return Semantics(
        toggled: saved,
        child: PodcastIconButton(
          label:
              '${saved ? '取消收藏单集' : '收藏单集'}${includeTitle ? ' ${item.title}' : ''}',
          onPressed: () => library.toggleFavorite(item),
          child: Icon(
            saved ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            color: MiuixTheme.of(context).colors.primary,
          ),
        ),
      );
    },
  );
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({
    required this.item,
    required this.onOpen,
    this.detail,
    this.library,
  });
  final Episode item;
  final VoidCallback onOpen;
  final String? detail;
  final UserLibrary? library;

  @override
  Widget build(BuildContext context) {
    final meta =
        detail ??
        [
          if (item.date case final date? when date.isNotEmpty) date,
          if (item.duration case final length?) formatPlaybackTime(length),
        ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: MiuixCard(
        child: MiuixBasicComponent(
          title: item.title,
          summary: meta.isEmpty ? null : meta,
          startAction: _Cover(url: item.art, label: item.show, size: 47),
          endActions: [
            if (library case final store?)
              _FavoriteButton(library: store, item: item),
            Icon(
              Icons.play_arrow_rounded,
              color: MiuixTheme.of(context).colors.primary,
            ),
          ],
          onClick: onOpen,
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, {this.compact = false});
  final String title;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = MiuixTheme.of(context);
    return Semantics(
      header: true,
      child: MiuixText(
        title,
        style: compact ? theme.textStyles.title3 : theme.textStyles.title1,
        color: theme.colors.onBackground,
        fontWeight: FontWeight.w700,
        height: 1.12,
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.message, {this.retry});
  final String message;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      if (retry != null)
        MiuixButton(onPressed: retry, child: const MiuixText('重试')),
    ],
  );
}

class _Cover extends StatelessWidget {
  const _Cover({this.url, required this.label, required this.size});
  final Uri? url;
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: colors.primaryContainer,
      child: Center(
        child: Text(
          label.isEmpty ? '♪' : label.characters.first.toUpperCase(),
          style: TextStyle(
            color: colors.onPrimaryContainer,
            fontSize: size * 0.42,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
    return ExcludeSemantics(
      child: ClipPath(
        clipper: ShapeBorderClipper(
          shape: MiuixSquircleBorder(cornerRadius: size * 0.13),
        ),
        child: SizedBox.square(
          dimension: size,
          child: url == null
              ? fallback
              : Image.network(
                  url.toString(),
                  fit: BoxFit.cover,
                  frameBuilder:
                      (context, child, frame, wasSynchronouslyLoaded) =>
                          wasSynchronouslyLoaded || frame != null
                          ? child
                          : fallback,
                  errorBuilder: (context, error, stack) => fallback,
                ),
        ),
      ),
    );
  }
}

class _RecordArtwork extends CustomPainter {
  const _RecordArtwork();

  @override
  void paint(Canvas canvas, Size size) {
    final brush = Paint()..color = const Color(0xff84566e);
    final center = Offset(size.width * 0.85, size.height * 0.21);
    canvas.drawCircle(center, size.width * 0.33, brush);
    brush
      ..color = const Color(0xffd395ab)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final fraction in [0.12, 0.17, 0.22, 0.27, 0.32]) {
      canvas.drawCircle(center, size.width * fraction, brush);
    }
    brush
      ..color = const Color(0xffe4afbd)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, size.width * 0.05, brush);
  }

  @override
  bool shouldRepaint(covariant _RecordArtwork oldDelegate) => false;
}

String _message(Object error) =>
    error is CatalogError ? error.message : '暂时无法读取，请稍后重试。';

class _MiniPlayer extends StatelessWidget {
  const _MiniPlayer({required this.playback, required this.onOpen});
  final Playback playback;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: playback,
    builder: (context, _) {
      final item = playback.episode;
      if (item == null) return const SizedBox.shrink();
      final length = playback.duration?.inMilliseconds ?? 0;
      final progress = length <= 0
          ? 0.0
          : (playback.position.inMilliseconds / length).clamp(0.0, 1.0);
      final c = MiuixTheme.of(context).colors;
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 5, 14, 8),
        child: MiuixCard(
          cornerRadius: 20,
          colors: MiuixCardColors(
            color: c.surfaceContainerHigh,
            contentColor: c.onSurfaceContainerHigh,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(5, 2, 5, 4),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: MiuixBasicComponent(
                        title: item.title,
                        content: [
                          MiuixText(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            fontWeight: FontWeight.w700,
                          ),
                          MiuixText(
                            playback.error ?? item.show,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            fontSize: 12,
                            color: c.onSurfaceVariantSummary,
                          ),
                        ],
                        startAction: _Cover(
                          url: item.art,
                          label: item.show,
                          size: 37,
                        ),
                        insideMargin: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        onClick: onOpen,
                      ),
                    ),
                    _PlayButton(playback: playback, foreground: false),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  child: Semantics(
                    label: '播放进度',
                    child: MiuixLinearProgressIndicator(
                      progress: progress,
                      height: 3,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.playback, required this.foreground});
  final Playback playback;
  final bool foreground;

  @override
  Widget build(BuildContext context) {
    final c = MiuixTheme.of(context).colors;
    final active = playback.playing || playback.loading;
    final color = foreground ? c.onPrimary : c.primary;
    return PodcastIconButton(
      label: active ? '暂停' : '播放',
      size: foreground ? 63 : 48,
      fill: foreground ? c.primary : null,
      onPressed: () => unawaited(active ? playback.pause() : playback.play()),
      child: playback.loading
          ? const SizedBox.square(
              dimension: 18,
              child: MiuixCircularProgressIndicator(),
            )
          : Icon(
              active ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: foreground ? 33 : 25,
              color: color,
            ),
    );
  }
}

class _NowPlaying extends StatefulWidget {
  const _NowPlaying({
    required this.playback,
    required this.transcripts,
    required this.library,
  });
  final Playback playback;
  final TranscriptLibrary transcripts;
  final UserLibrary library;

  @override
  State<_NowPlaying> createState() => _NowPlayingState();
}

class _NowPlayingState extends State<_NowPlaying> {
  double? _scrub;
  String? _scrubEpisode;
  final _page = ScrollController();
  final _transcript = GlobalKey();

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _openTranscript() {
    final target = _transcript.currentContext;
    if (target != null) {
      unawaited(
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 250),
        ),
      );
    } else if (_page.hasClients) {
      unawaited(
        _page.animateTo(
          _page.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  void _resetScrub() {
    if (_scrub == null) return;
    setState(() {
      _scrub = null;
      _scrubEpisode = null;
    });
  }

  void _commitScrub() {
    if (!mounted) return;
    final playback = widget.playback;
    final preview = _scrub;
    final episode = _scrubEpisode;
    if (preview == null) return;
    _resetScrub();
    if (episode == playback.episode?.id) {
      unawaited(playback.seek(Duration(milliseconds: preview.round())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = MiuixTheme.of(context).colors;
    return Scaffold(
      body: MiuixScaffold(
        topBar: MiuixSmallTopAppBar(
          title: '正在播放',
          navigationIcon: PodcastIconButton(
            label: '收起播放器',
            onPressed: () => Navigator.of(context).pop(),
            child: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
          ),
          actions: [
            ListenableBuilder(
              listenable: widget.playback,
              builder: (context, _) => switch (widget.playback.episode) {
                final item? => _FavoriteButton(
                  library: widget.library,
                  item: item,
                  includeTitle: false,
                ),
                null => const SizedBox.shrink(),
              },
            ),
            PodcastIconButton(
              label: '查看逐字稿',
              onPressed: _openTranscript,
              child: const Icon(Icons.subtitles_outlined, size: 23),
            ),
          ],
        ),
        content: (padding) => ListenableBuilder(
          listenable: widget.playback,
          builder: (context, _) {
            final playback = widget.playback;
            final item = playback.episode;
            if (item == null) return const SizedBox.shrink();
            final width = MediaQuery.sizeOf(context).width - padding.horizontal;
            final coverSize = (width - 82).clamp(100.0, 318.0);
            final end = (playback.duration?.inMilliseconds ?? 0).toDouble();
            final position =
                ((_scrubEpisode == item.id ? _scrub : null) ??
                        playback.position.inMilliseconds.toDouble())
                    .clamp(0.0, end);
            final canSeek =
                end > 0 && !playback.loading && playback.error == null;
            void relative(int seconds) => unawaited(
              playback.seek(playback.position + Duration(seconds: seconds)),
            );
            return ListView(
              controller: _page,
              padding: padding + const EdgeInsets.fromLTRB(18, 10, 18, 24),
              children: [
                Center(
                  child: _Cover(
                    label: item.show,
                    url: item.art,
                    size: coverSize,
                  ),
                ),
                const SizedBox(height: 18),
                MiuixCard(
                  cornerRadius: 24,
                  insideMargin: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Heading(item.title, compact: true),
                      const SizedBox(height: 5),
                      MiuixText(
                        item.show,
                        color: c.onSurfaceVariantSummary,
                        fontSize: 15,
                      ),
                      const SizedBox(height: 17),
                      Semantics(
                        label: '播放进度',
                        value: formatPlaybackTime(
                          Duration(milliseconds: position.round()),
                        ),
                        increasedValue: canSeek
                            ? formatPlaybackTime(
                                Duration(
                                  milliseconds: (position + 10000)
                                      .clamp(0, end)
                                      .round(),
                                ),
                              )
                            : null,
                        decreasedValue: canSeek
                            ? formatPlaybackTime(
                                Duration(
                                  milliseconds: (position - 10000)
                                      .clamp(0, end)
                                      .round(),
                                ),
                              )
                            : null,
                        onIncrease: canSeek ? () => relative(10) : null,
                        onDecrease: canSeek ? () => relative(-10) : null,
                        child: Listener(
                          // Single taps in the library update the value without
                          // firing the drag-finished callback.
                          onPointerUp: (_) => WidgetsBinding.instance
                              .addPostFrameCallback((_) => _commitScrub()),
                          onPointerCancel: (_) => _resetScrub(),
                          child: MiuixSlider(
                            key: ValueKey(item.id),
                            value: position,
                            max: end <= 0 ? 1 : end,
                            enabled: canSeek,
                            onValueChanged: (value) => setState(() {
                              _scrub = value;
                              _scrubEpisode = item.id;
                            }),
                            onValueChangeFinished: _commitScrub,
                          ),
                        ),
                      ),
                      const SizedBox(height: 7),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          MiuixText(
                            formatPlaybackTime(
                              Duration(milliseconds: position.round()),
                            ),
                            color: c.onSurfaceVariantSummary,
                            fontSize: 13,
                          ),
                          MiuixText(
                            end <= 0
                                ? '—'
                                : formatPlaybackTime(
                                    Duration(milliseconds: end.round()),
                                  ),
                            color: c.onSurfaceVariantSummary,
                            fontSize: 13,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Center(
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 5,
                          children: [
                            PodcastIconButton(
                              label: '后退 15 秒',
                              onPressed: canSeek ? () => relative(-15) : null,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.replay_rounded,
                                    color: c.onSurfaceContainer,
                                    size: 20,
                                  ),
                                  MiuixText(
                                    '15 秒',
                                    color: c.onSurfaceVariantSummary,
                                    fontSize: 10,
                                  ),
                                ],
                              ),
                            ),
                            _PlayButton(playback: playback, foreground: true),
                            PodcastIconButton(
                              label: '前进 30 秒',
                              onPressed: canSeek ? () => relative(30) : null,
                              child: Icon(
                                Icons.forward_30_rounded,
                                color: c.onSurfaceContainer,
                                size: 26,
                              ),
                            ),
                            Tooltip(
                              message: '播放倍速',
                              child: MiuixOverlayIconDropdownMenu(
                                renderInRootScaffold: false,
                                minWidth: 52,
                                minHeight: 48,
                                backgroundColor: c.surfaceContainerHigh,
                                entry: MiuixDropdownEntry(
                                  items: [
                                    for (final rate in playbackRates)
                                      MiuixDropdownItem(
                                        text:
                                            '${rate.toStringAsFixed(rate == rate.roundToDouble() ? 0 : 2)}×',
                                        selected: rate == playback.speed,
                                        onClick: () =>
                                            unawaited(playback.setSpeed(rate)),
                                      ),
                                  ],
                                ),
                                child: MiuixText(
                                  '${playback.speed}×',
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (playback.error case final error?)
                        Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: _Message(error),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                KeyedSubtree(
                  key: _transcript,
                  child: MiuixCard(
                    cornerRadius: 22,
                    insideMargin: const EdgeInsets.all(14),
                    child: TranscriptPanel(
                      key: ValueKey(item.id),
                      episode: item,
                      playback: playback,
                      library: widget.transcripts,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
