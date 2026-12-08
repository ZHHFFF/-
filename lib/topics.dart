enum PodcastTopic {
  society('社会与文化'),
  news('新闻'),
  business('商业'),
  technology('科技'),
  science('科学'),
  arts('艺术与故事'),
  comedy('喜剧与休闲'),
  education('教育'),
  history('历史'),
  wellbeing('健康与生活'),
  sports('体育'),
  other('其他');

  const PodcastTopic(this.label);
  final String label;

  static PodcastTopic? fromKey(Object? key) {
    for (final topic in values) {
      if (topic.name == key) return topic;
    }
    return null;
  }

  static PodcastTopic? fromLabel(String? value) {
    if (value == null) return null;
    for (final topic in values) {
      if (value == topic.label) return topic;
    }
    return switch (value.trim().toLowerCase()) {
      'society & culture' ||
      'personal journals' ||
      'relationships' ||
      'philosophy' ||
      'documentary' ||
      'true crime' ||
      '社会与文化' ||
      '犯罪纪实' => society,
      'news' ||
      'daily news' ||
      'news commentary' ||
      'politics' ||
      'business news' ||
      'sports news' ||
      'tech news' ||
      'entertainment news' ||
      '每日新闻' ||
      '新闻评论' => news,
      'business' ||
      'entrepreneurship' ||
      'investing' ||
      'careers' ||
      'management' ||
      'marketing' ||
      'non-profit' ||
      '商务' ||
      '创业' ||
      '投资' => business,
      'technology' || '技术' => technology,
      'science' ||
      'astronomy' ||
      'chemistry' ||
      'earth sciences' ||
      'life sciences' ||
      'mathematics' ||
      'natural sciences' ||
      'nature' ||
      'physics' ||
      'social sciences' => science,
      'arts' ||
      'books' ||
      'fiction' ||
      'design' ||
      'performing arts' ||
      'visual arts' ||
      'music' ||
      '艺术' ||
      '图书' => arts,
      'comedy' ||
      'improv' ||
      'stand-up' ||
      'comedy interviews' ||
      'leisure' ||
      'games' ||
      'hobbies' ||
      'tv & film' ||
      '喜剧' ||
      '休闲' => comedy,
      'education' ||
      'language learning' ||
      'how to' ||
      'self-improvement' => education,
      'history' => history,
      'health & fitness' ||
      'fitness' ||
      'mental health' ||
      'nutrition' ||
      'medicine' ||
      'health' ||
      '健康与健身' => wellbeing,
      'sports' ||
      'baseball' ||
      'basketball' ||
      'football' ||
      'golf' ||
      'hockey' ||
      'rugby' ||
      'running' ||
      'soccer' ||
      'tennis' ||
      'volleyball' => sports,
      _ => null,
    };
  }
}
