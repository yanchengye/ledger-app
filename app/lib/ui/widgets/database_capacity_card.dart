import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';

/// Formats a byte count for the database capacity bar: B / KB / MB / GB / TB.
/// Keeps three significant digits at most (e.g. `8.42 MB`, `12.3 MB`,
/// `500 MB`) so the number stays short on a phone-width row.
String formatStorageBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = value >= 100 ? 0 : (value >= 10 ? 1 : 2);
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}

/// 「我的 → 数据与同步」 card: a capacity bar for the Supabase project database.
///
/// The value comes from the `get_database_usage` SQL function and is the
/// whole project database size (all accounts and tables), not the signed-in
/// user's own rows. Refreshing is best-effort: sync and the rest of the page
/// keep working when the query is not available yet.
class DatabaseCapacityCard extends StatefulWidget {
  const DatabaseCapacityCard({super.key, required this.state});

  final AppState state;

  @override
  State<DatabaseCapacityCard> createState() => _DatabaseCapacityCardState();
}

class _DatabaseCapacityCardState extends State<DatabaseCapacityCard> {
  @override
  void initState() {
    super.initState();
    final state = widget.state;
    // If the session was restored after the last sync attempt, make sure the
    // bar still gets populated when this page is first built.
    if (state.isCloudSignedIn &&
        (state.cloud?.isEnabled ?? false) &&
        state.databaseUsage == null &&
        !state.databaseUsageLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.state.refreshDatabaseUsage();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.state,
      builder: (context, _) => _buildCard(widget.state),
    );
  }

  Widget _buildCard(AppState state) {
    final cloudReady =
        (state.cloud?.isEnabled ?? false) && state.isCloudSignedIn;
    final usage = state.databaseUsage;
    final loading = state.databaseUsageLoading;
    final error = state.databaseUsageError;
    final hasUsage = cloudReady && usage != null;

    final double ratio =
        hasUsage ? usage.ratio : 0.0;
    final overQuota = hasUsage && usage.usedBytes >= usage.quotaBytes;
    final percent = hasUsage ? ratio * 100 : 0.0;
    final percentText = !hasUsage
        ? ''
        : percent > 0 && percent < 0.1
        ? '<0.1%'
        : '${percent.toStringAsFixed(percent < 10 ? 1 : 0)}%';
    final barColor = overQuota ? AppColors.expense : AppColors.primary;

    return GlassCard(
      key: const ValueKey('database-capacity-card'),
      radius: 22,
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.primary.withValues(alpha: 0.12),
                ),
                child: const Icon(
                  Icons.storage_rounded,
                  size: 21,
                  color: AppColors.primaryDeep,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '数据库容量',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Supabase 云端数据库 · 整个项目共用',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: AppColors.ink3),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const ValueKey('database-capacity-refresh'),
                tooltip: '刷新数据库容量',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: AppColors.ink3,
                onPressed: (!cloudReady || loading)
                    ? null
                    : () => state.refreshDatabaseUsage(),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (hasUsage) ...[
            Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '已用 ${formatStorageBytes(usage.usedBytes)}',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                          TextSpan(
                            text:
                                '  /  ${formatStorageBytes(usage.quotaBytes)}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: AppColors.ink3,
                            ),
                          ),
                        ],
                      ),
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  percentText,
                  key: const ValueKey('database-capacity-percent'),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: overQuota ? AppColors.expense : AppColors.primaryDeep,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 4),
              ],
            ),
            const SizedBox(height: 8),
          ],
          _buildBar(
            value: ratio.clamp(0.0, 1.0).toDouble(),
            color: barColor,
            percentText: hasUsage ? percentText : null,
          ),
          const SizedBox(height: 8),
          if (!cloudReady)
            const _HintText('登录云端账号并同步后，显示 Supabase 数据库已用容量')
          else if (usage == null && loading)
            const _HintText('正在查询云端数据库容量…')
          else if (usage == null)
            _ErrorHint(
              message: error ?? '尚未获取到数据库容量',
              onRetry: () => state.refreshDatabaseUsage(),
            )
          else if (error != null)
            _ErrorHint(
              message: '刷新失败：$error',
              onRetry: () => state.refreshDatabaseUsage(),
            )
          else
            _HintText(
              overQuota
                  ? '已超出容量配额，请清理数据或升级套餐'
                  : '剩余 ${formatStorageBytes(usage.quotaBytes - usage.usedBytes)}'
                      ' · 配额 ${formatStorageBytes(usage.quotaBytes)}',
            ),
        ],
      ),
    );
  }

  Widget _buildBar({
    required double value,
    required Color color,
    String? percentText,
  }) {
    return Semantics(
      label: 'Supabase 数据库已用容量',
      value: percentText,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          key: const ValueKey('database-capacity-bar'),
          value: value,
          minHeight: 8,
          backgroundColor: const Color(0x14463728),
          valueColor: AlwaysStoppedAnimation<Color>(color),
        ),
      ),
    );
  }
}

class _HintText extends StatelessWidget {
  const _HintText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 11.5, color: AppColors.ink2, height: 1.35),
    );
  }
}

class _ErrorHint extends StatelessWidget {
  const _ErrorHint({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: Icon(Icons.info_outline_rounded,
              size: 14, color: AppColors.expense),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.expense,
              height: 1.35,
            ),
          ),
        ),
        TextButton(
          onPressed: onRetry,
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
            minimumSize: const Size(0, 30),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: const Text('重试', style: TextStyle(fontSize: 11.5)),
        ),
      ],
    );
  }
}