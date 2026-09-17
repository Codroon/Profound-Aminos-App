import 'package:flutter/material.dart';

import '../../../../core/theme/app_tokens.dart';

/// How a service is doing, as far as the app can tell from its last call.
enum ServiceHealth { connected, failing, notSetUp, unknown }

/// One row of the "Connected services" block: a name, a dot, and a line
/// saying what the dot means — which is what an owner actually wants from a
/// settings screen: is everything still talking to everything.
class ServiceStatusRow extends StatelessWidget {
  const ServiceStatusRow({
    super.key,
    required this.name,
    required this.health,
    required this.detail,
    this.onTap,
  });

  final String name;
  final ServiceHealth health;

  /// Where it's connected to, or what went wrong.
  final String detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final (color, label) = switch (health) {
      ServiceHealth.connected => (t.success, 'Connected'),
      ServiceHealth.failing => (t.error, 'Not responding'),
      ServiceHealth.notSetUp => (t.textSecondary, 'Not set up'),
      ServiceHealth.unknown => (t.textSecondary, 'Checking…'),
    };
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 14, 13),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                boxShadow:
                    health == ServiceHealth.connected
                        ? [
                          BoxShadow(
                            color: color.withValues(alpha: 0.5),
                            blurRadius: 6,
                          ),
                        ]
                        : null,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: t.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: t.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: t.textSecondary.withValues(alpha: 0.7),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
