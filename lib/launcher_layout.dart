enum LauncherSection { pinned, recent, quick, apps }

/// User-defined order and visibility, shared by both Launcher sizes.
class LauncherLayout {
  const LauncherLayout({
    this.order = LauncherSection.values,
    this.hidden = const {LauncherSection.apps},
    this.desktop = true,
    this.services = true,
  });

  final List<LauncherSection> order;
  final Set<LauncherSection> hidden;
  final bool desktop, services;

  LauncherLayout copyWith({
    List<LauncherSection>? order,
    Set<LauncherSection>? hidden,
    bool? desktop,
    bool? services,
  }) => LauncherLayout(
    order: order ?? this.order,
    hidden: hidden ?? this.hidden,
    desktop: desktop ?? this.desktop,
    services: services ?? this.services,
  );

  static LauncherLayout read(Object? raw) {
    if (raw is! Map) return const LauncherLayout();
    Set<LauncherSection> sections(Object? value) => {
      if (value is List)
        for (final name in value)
          for (final section in LauncherSection.values)
            if (section.name == name) section,
    };
    return LauncherLayout(
      order: {...sections(raw['order']), ...LauncherSection.values}.toList(),
      hidden: raw['hidden'] is List
          ? sections(raw['hidden'])
          : const {LauncherSection.apps},
      desktop: raw['desktop'] != false,
      services: raw['services'] != false,
    );
  }

  Map<String, Object> toJson() => {
    'order': order.map((s) => s.name).toList(),
    'hidden': hidden.map((s) => s.name).toList(),
    'desktop': desktop,
    'services': services,
  };
}
