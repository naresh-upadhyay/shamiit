import 'package:shamiit_core/config/app_config.dart';
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';

Color _parseHexOrColor(dynamic val, Color fallback) {
  if (val is Color) return val;
  if (val is String && val.isNotEmpty) {
    try {
      final hex = val.replaceAll('#', '');
      if (hex.length == 6) {
        return Color(int.parse('FF$hex', radix: 16));
      } else if (hex.length == 8) {
        return Color(int.parse(hex, radix: 16));
      }
    } catch (_) {}
  }
  return fallback;
}

class BoardBottomWidgets extends StatelessWidget {
  final Map<String, dynamic> overviewData;
  final VoidCallback? onViewAllActivity;

  const BoardBottomWidgets({
    super.key,
    required this.overviewData,
    this.onViewAllActivity,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 1150;
        if (isWide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 4,
                child: _buildRecentActivityCard(context, isDark),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 3,
                child: _buildWorkByTypeCard(context, isDark),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 4,
                child: _buildWorkByCategoryCard(context, isDark),
              ),
            ],
          );
        } else {
          return Column(
            children: [
              _buildRecentActivityCard(context, isDark),
              const SizedBox(height: 16),
              _buildWorkByTypeCard(context, isDark),
              const SizedBox(height: 16),
              _buildWorkByCategoryCard(context, isDark),
            ],
          );
        }
      },
    );
  }

  Widget _buildRecentActivityCard(BuildContext context, bool isDark) {
    final displayLogs = overviewData['recent_activity'] as List<dynamic>? ?? [];

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF13182C) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF1F293D) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Recent Activity',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: onViewAllActivity,
                child: Text(
                  'View All',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (displayLogs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'No recent activity recorded yet.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                ),
              ),
            )
          else
            ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: displayLogs.length.clamp(0, 4),
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final log = displayLogs[index] as Map<String, dynamic>;
              final actor = log['actor_name']?.toString() ?? 'User';
              final action = log['action']?.toString() ??
                  log['activity_type']?.toString() ??
                  '';
              final timeAgo = log['time_ago']?.toString() ?? 'Just now';
              final avatar = log['avatar']?.toString() ?? '';
              final resolvedAvatar = AppConfig.resolveUrl(avatar);
              final isSystem = actor.toLowerCase() == 'system';

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 14,
                    backgroundColor: isSystem
                        ? const Color(0xFFE0E7FF)
                        : const Color(0xFFE2E8F0),
                    backgroundImage: resolvedAvatar.isNotEmpty
                        ? NetworkImage(resolvedAvatar)
                        : null,
                    onBackgroundImageError:
                        resolvedAvatar.isNotEmpty ? (_, __) {} : null,
                    child: resolvedAvatar.isEmpty
                        ? Icon(
                            isSystem
                                ? Icons.computer_outlined
                                : Icons.person_outline,
                            size: 14,
                            color: isSystem
                                ? Theme.of(context).colorScheme.primary
                                : const Color(0xFF64748B),
                          )
                        : null,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        RichText(
                          text: TextSpan(
                            style: TextStyle(
                              fontSize: 12.5,
                              color: isDark
                                  ? const Color(0xFFCBD5E1)
                                  : const Color(0xFF334155),
                              height: 1.35,
                            ),
                            children: [
                              TextSpan(
                                text: '$actor ',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600),
                              ),
                              TextSpan(text: action),
                            ],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          timeAgo,
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark
                                ? const Color(0xFF64748B)
                                : const Color(0xFF94A3B8),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildWorkByTypeCard(BuildContext context, bool isDark) {
    final rawTypes = overviewData['work_by_type'] as List<dynamic>? ?? [];
    final typesList = rawTypes
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    int totalCount = 0;
    for (var t in typesList) {
      totalCount += (t['count'] as num?)?.toInt() ?? 0;
    }

    final colorMap = {
      'task': const Color(0xFF3B82F6),
      'story': const Color(0xFF38BDF8),
      'bug': const Color(0xFFEF4444),
      'epic': const Color(0xFF8B5CF6),
      'incident': const Color(0xFFF59E0B),
      'issue': const Color(0xFFF59E0B),
      'other': const Color(0xFF94A3B8),
    };

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF13182C) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF1F293D) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Work by Type',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              // Donut Chart
              SizedBox(
                height: 120,
                width: 120,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    PieChart(
                      PieChartData(
                        sectionsSpace: 2,
                        centerSpaceRadius: 38,
                        startDegreeOffset: -90,
                        sections: typesList.isEmpty
                            ? [
                                PieChartSectionData(
                                  color: isDark
                                      ? const Color(0xFF1F293D)
                                      : const Color(0xFFE2E8F0),
                                  value: 1,
                                  showTitle: false,
                                  radius: 16,
                                ),
                              ]
                            : typesList.map((item) {
                                final count =
                                    (item['count'] as num?)?.toDouble() ?? 1.0;
                                final typeName =
                                    (item['type'] ?? item['name'] ?? 'other')
                                        .toString()
                                        .toLowerCase();
                                final fallbackCol = colorMap[typeName] ??
                                    const Color(0xFF94A3B8);
                                final col = _parseHexOrColor(
                                    item['color'], fallbackCol);
                                return PieChartSectionData(
                                  color: col,
                                  value: count,
                                  showTitle: false,
                                  radius: 16,
                                );
                              }).toList(),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$totalCount',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color:
                                isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          'Work Items',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w500,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 18),
              // Legend list
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: typesList.isEmpty
                      ? [
                          Text(
                            'No work items yet.',
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ]
                      : typesList.map((item) {
                          final typeName =
                              (item['type'] ?? item['name'] ?? 'Other')
                                  .toString();
                          final count = (item['count'] as num?)?.toInt() ?? 0;
                          final pct = (item['percentage'] as num?)?.toInt() ??
                              ((count * 100) ~/
                                  (totalCount > 0 ? totalCount : 1));
                          final fallbackCol =
                              colorMap[typeName.toLowerCase()] ??
                                  const Color(0xFF94A3B8);
                          final col =
                              _parseHexOrColor(item['color'], fallbackCol);

                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2.5),
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                                color: col, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              typeName,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: isDark
                                    ? const Color(0xFFCBD5E1)
                                    : const Color(0xFF475569),
                              ),
                            ),
                          ),
                          Text(
                            '$count ($pct%)',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWorkByCategoryCard(BuildContext context, bool isDark) {
    final rawCats = overviewData['work_by_category'] as List<dynamic>? ?? [];
    final catList = rawCats
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    int maxCount = 1;
    for (var c in catList) {
      final cnt = (c['count'] as num?)?.toInt() ?? 0;
      if (cnt > maxCount) maxCount = cnt;
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF13182C) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF1F293D) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Work by Category',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 12),
          if (catList.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'No category distribution yet.',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: catList.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final c = catList[index];
                final name =
                    (c['category'] ?? c['name'] ?? 'General').toString();
                final count = (c['count'] as num?)?.toInt() ?? 0;
                final ratio = (count / maxCount).clamp(0.05, 1.0);

              return Row(
                children: [
                  SizedBox(
                    width: 105,
                    child: Text(
                      name,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: isDark
                            ? const Color(0xFFCBD5E1)
                            : const Color(0xFF475569),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Stack(
                      children: [
                        Container(
                          height: 8,
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        FractionallySizedBox(
                          widthFactor: ratio,
                          child: Container(
                            height: 8,
                            decoration: BoxDecoration(
                              color: const Color(0xFF3B82F6),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 24,
                    child: Text(
                      '$count',
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
