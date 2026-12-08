import 'package:flutter_miuix/miuix.dart';
import 'package:material_ui/material_ui.dart';

import 'catalog.dart';
import 'charts.dart';
import 'recommendations.dart';
import 'topics.dart';
import 'user_library.dart';

class DiscoveryController extends ChangeNotifier {
  DiscoveryController(this._repository) {
    for (final region in DirectoryStore.values) {
      _load(region);
    }
  }

  final ChartRepository? _repository;
  final _charts = <DirectoryStore, ChartView>{};
  final _loading = <DirectoryStore>{};
  DirectoryStore _region = DirectoryStore.china;
  PodcastTopic? _topic;
  bool _showCharts = false;
  bool _disposed = false;

  DirectoryStore get region => _region;
  PodcastTopic? get topic => _topic;
  bool get showCharts => _showCharts;
  ChartView? get current => _charts[_region];
  bool get loading => _loading.contains(_region);
  Iterable<ChartView> get availableCharts sync* {
    for (final region in DirectoryStore.values) {
      if (_charts[region] case final chart?) yield chart;
    }
  }

  void selectTopic(PodcastTopic? topic) {
    if (_topic == topic) return;
    _topic = topic;
    notifyListeners();
  }

  void showChartPage(bool show) {
    if (_showCharts == show) return;
    _showCharts = show;
    notifyListeners();
  }

  void selectRegion(DirectoryStore region) {
    if (_region == region) return;
    _region = region;
    notifyListeners();
  }

  void refresh() => _load(_region, refresh: true);

  Future<void> _load(DirectoryStore region, {bool refresh = false}) async {
    final repository = _repository;
    if (repository == null || !_loading.add(region)) return;
    if (refresh) notifyListeners();
    final view = await repository.load(region, refresh: refresh);
    if (_disposed) return;
    _charts[region] = view;
    _loading.remove(region);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class DiscoveryPage extends StatelessWidget {
  const DiscoveryPage({
    super.key,
    required this.controller,
    required this.library,
    required this.hero,
    required this.onOpen,
    required this.onImport,
  });

  final DiscoveryController controller;
  final UserLibrary library;
  final Widget hero;
  final ValueChanged<DiscoveryPick> onOpen;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, library]),
    builder: (context, _) {
      final colors = MiuixTheme.of(context).colors;
      return ListView(
        key: const PageStorageKey('discover'),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        children: [
          Semantics(
            header: true,
            child: MiuixText(
              '发现',
              style: MiuixTheme.of(context).textStyles.title1,
              color: colors.onBackground,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          if (!controller.showCharts && controller.topic == null) ...[
            hero,
            const SizedBox(height: 13),
          ],
          _ChoiceRow(
            choices: [
              (
                label: '为你推荐',
                selected: !controller.showCharts,
                action: () => controller.showChartPage(false),
              ),
              (
                label: '地区榜单',
                selected: controller.showCharts,
                action: () => controller.showChartPage(true),
              ),
            ],
          ),
          const SizedBox(height: 13),
          if (controller.showCharts)
            _chartBody(context, controller.current, controller.loading)
          else
            _recommendBody(context),
          const SizedBox(height: 13),
          MiuixCard(
            child: MiuixBasicComponent(
              title: '找节目或导入 RSS',
              startAction: Icon(Icons.rss_feed_rounded, color: colors.primary),
              endActions: const [Icon(Icons.chevron_right)],
              onClick: onImport,
            ),
          ),
        ],
      );
    },
  );

  Widget _recommendBody(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final topic = controller.topic;
    final interested = topic != null && library.interests.contains(topic);
    final suggestions = recommendShows(
      [
        ...editorialPicks,
        for (final view in controller.availableCharts)
          if (view.snapshot case final chart?)
            for (final row in chart.entries)
              DiscoveryPick.fromChart(
                row,
                chart.region,
                cached: view.fromCache,
              ),
      ],
      library,
      filter: topic,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const MiuixText('浏览分类', fontSize: 19, fontWeight: FontWeight.w700),
        const SizedBox(height: 6),
        _ChoiceRow(
          choices: [
            (
              label: '全部分类',
              selected: topic == null,
              action: () => controller.selectTopic(null),
            ),
            for (final option in PodcastTopic.values)
              if (option != PodcastTopic.other)
                (
                  label: option.label,
                  selected: topic == option,
                  action: () => controller.selectTopic(option),
                ),
          ],
        ),
        if (topic != null)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: MiuixButton(
              onPressed: () => library.toggleInterest(topic),
              minWidth: 0,
              minHeight: 44,
              child: Text(
                interested ? '取消「${topic.label}」兴趣' : '添加「${topic.label}」兴趣',
              ),
            ),
          ),
        const SizedBox(height: 14),
        MiuixText(
          topic == null ? '为你推荐的节目' : '${topic.label}节目',
          fontSize: 19,
          fontWeight: FontWeight.w700,
        ),
        const SizedBox(height: 6),
        if (suggestions.isEmpty)
          MiuixText(
            '这个分类目前没有可推荐的节目。可以换一个分类，或用搜索查找。',
            color: colors.onSurfaceVariantSummary,
          )
        else
          MiuixCard(
            child: Column(
              children: [
                for (final (index, row) in suggestions.indexed) ...[
                  if (index != 0) const MiuixHorizontalDivider(),
                  MiuixBasicComponent(
                    key: ValueKey('recommend/${row.pick.key}'),
                    title: row.pick.title,
                    summary: [
                      if (row.pick.author.isNotEmpty) row.pick.author,
                      row.pick.sourceLabel,
                      ...row.reasons,
                    ].join(' · '),
                    endActions: const [Icon(Icons.chevron_right)],
                    onClick: () => onOpen(row.pick),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _chartBody(BuildContext context, ChartView? view, bool loading) {
    final colors = MiuixTheme.of(context).colors;
    final chart = view?.snapshot;
    final published = chart?.published.toLocal();
    final time = published == null
        ? ''
        : '${published.month} 月 ${published.day} 日 ${published.hour.toString().padLeft(2, '0')}:${published.minute.toString().padLeft(2, '0')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ChoiceRow(
          choices: [
            (
              label: '中国大陆区',
              selected: controller.region == DirectoryStore.china,
              action: () => controller.selectRegion(DirectoryStore.china),
            ),
            (
              label: '美国区（国际）',
              selected: controller.region == DirectoryStore.international,
              action: () =>
                  controller.selectRegion(DirectoryStore.international),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: MiuixText(
                'Apple iTunes Store · ${controller.region == DirectoryStore.china ? '中国大陆区' : '美国区'}',
                color: colors.onSurfaceVariantSummary,
                fontSize: 14,
              ),
            ),
            MiuixButton(
              onPressed: loading ? null : controller.refresh,
              minWidth: 0,
              minHeight: 44,
              child: const Text('刷新榜单'),
            ),
          ],
        ),
        if (loading)
          Semantics(
            label: '正在读取公开榜单',
            child: const MiuixLinearProgressIndicator(),
          )
        else if (chart == null) ...[
          MiuixText('榜单暂不可用，暂无有效缓存。', color: colors.onSurfaceVariantSummary),
          const SizedBox(height: 6),
          MiuixButton(
            onPressed: () => controller.showChartPage(false),
            minWidth: 0,
            minHeight: 44,
            child: const Text('去看编辑精选'),
          ),
        ] else ...[
          MiuixText(
            view!.refreshFailed
                ? '刷新失败，正在显示缓存榜单 · $time'
                : view.fromCache
                ? '缓存榜单 · $time'
                : '榜单更新 · $time',
            color: colors.onSurfaceVariantSummary,
            fontSize: 14,
          ),
          const SizedBox(height: 8),
          MiuixCard(
            child: Column(
              children: [
                for (final (index, row) in chart.entries.indexed) ...[
                  if (index != 0) const MiuixHorizontalDivider(),
                  MiuixBasicComponent(
                    startAction: SizedBox(
                      width: 38,
                      child: MiuixText(
                        row.rank.toString(),
                        textAlign: TextAlign.center,
                        color: colors.primary,
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    title: row.title,
                    summary: [
                      row.author,
                      row.topic.label,
                    ].where((text) => text.isNotEmpty).join(' · '),
                    endActions: const [Icon(Icons.chevron_right)],
                    onClick: () =>
                        onOpen(DiscoveryPick.fromChart(row, chart.region)),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

typedef _Choice = ({String label, bool selected, VoidCallback action});

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({required this.choices});
  final List<_Choice> choices;

  @override
  Widget build(BuildContext context) {
    final c = MiuixTheme.of(context).colors;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final item in choices)
            Padding(
              padding: const EdgeInsets.only(right: 7),
              child: Semantics(
                selected: item.selected,
                child: MiuixButton(
                  minWidth: 0,
                  minHeight: 44,
                  colors: MiuixButtonColors(
                    color: item.selected ? c.primary : c.surfaceContainer,
                    contentColor: item.selected
                        ? c.onPrimary
                        : c.onSurfaceContainer,
                    disabledColor: c.disabledPrimaryButton,
                    disabledContentColor: c.disabledOnPrimaryButton,
                  ),
                  onPressed: item.action,
                  child: Text(item.label),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
