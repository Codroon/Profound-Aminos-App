import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/app_format.dart';
import '../../models/revenue_metrics.dart';

/// Everything under the revenue chart: the four figures an owner asks for
/// first, where the money went, who bought, and what sold.
///
/// All of it is for the chart's window, and every change badge compares
/// against the same-length window before it — the one the dashed line on
/// the chart already shows.
class RevenueMetricsSection extends StatelessWidget {
  const RevenueMetricsSection({
    super.key,
    required this.metrics,
    required this.loading,
    this.comparisonLabel,
  });

  final RevenueMetrics? metrics;
  final bool loading;

  /// "Yesterday", "Previous period" — what the badges compare against.
  final String? comparisonLabel;

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    if (m == null) return loading ? const _Skeleton() : const SizedBox.shrink();
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: loading ? 0.6 : 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _KpiGrid(
            current: m.current,
            previous: m.previous,
            comparisonLabel: comparisonLabel,
          ),
          const SizedBox(height: 14),
          _BreakdownCard(b: m.current),
          if (m.customers != null && !m.customers!.isEmpty) ...[
            const SizedBox(height: 14),
            _CustomersCard(split: m.customers!),
          ],
          if (m.topProducts.isNotEmpty) ...[
            const SizedBox(height: 14),
            _TopProductsCard(products: m.topProducts),
          ],
        ],
      ),
    );
  }
}

// ── Shared chrome ────────────────────────────────────────────────────────────

class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: padding ?? const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: t.border.withValues(alpha: dark ? 0.55 : 0.75),
        ),
      ),
      child: child,
    );
  }
}

class _CardTitle extends StatelessWidget {
  const _CardTitle(this.text, {this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.1,
              color: t.textPrimary,
            ),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

const TextStyle _figures = TextStyle(
  fontFeatures: [FontFeature.tabularFigures()],
);

// ── KPIs ─────────────────────────────────────────────────────────────────────

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({
    required this.current,
    required this.previous,
    required this.comparisonLabel,
  });

  final RevenueBreakdown current;
  final RevenueBreakdown? previous;
  final String? comparisonLabel;

  @override
  Widget build(BuildContext context) {
    final p = previous;
    Widget tile(String label, String value, double? change) => Expanded(
      child: _KpiTile(
        label: label,
        value: value,
        change: change,
        comparisonLabel: comparisonLabel,
      ),
    );
    return Column(
      children: [
        Row(
          children: [
            tile(
              'Orders',
              AppFormat.count(current.ordersCount),
              percentChange(current.ordersCount, p?.ordersCount),
            ),
            const SizedBox(width: 12),
            tile(
              'Avg order value',
              AppFormat.money(current.avgOrderValue),
              percentChange(current.avgOrderValue, p?.avgOrderValue),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            tile(
              'Items sold',
              AppFormat.count(current.itemsSold),
              percentChange(current.itemsSold, p?.itemsSold),
            ),
            const SizedBox(width: 12),
            tile(
              'Items per order',
              current.itemsPerOrder.toStringAsFixed(1),
              percentChange(current.itemsPerOrder, p?.itemsPerOrder),
            ),
          ],
        ),
      ],
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.label,
    required this.value,
    required this.change,
    required this.comparisonLabel,
  });

  final String label;
  final String value;
  final double? change;
  final String? comparisonLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return _Card(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: t.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _figures.copyWith(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: t.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          _ChangeBadge(change: change, against: comparisonLabel),
        ],
      ),
    );
  }
}

/// `▲ 12% vs Yesterday`, `▼ 8% vs Previous period`, or a quiet dash when
/// there's nothing to compare with.
class _ChangeBadge extends StatelessWidget {
  const _ChangeBadge({required this.change, required this.against});

  final double? change;
  final String? against;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = change;
    if (c == null || against == null) {
      return Text(
        against == null ? 'No earlier period' : 'No earlier data',
        style: TextStyle(fontSize: 11.5, color: t.textSecondary),
      );
    }
    final flat = c.abs() < 0.05;
    final up = c > 0;
    final color = flat ? t.textSecondary : (up ? t.success : t.error);
    final arrow = flat ? '' : (up ? '▲ ' : '▼ ');
    return RichText(
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      text: TextSpan(
        style: TextStyle(fontSize: 11.5, color: t.textSecondary),
        children: [
          TextSpan(
            text: '$arrow${c.abs().toStringAsFixed(c.abs() >= 10 ? 0 : 1)}%',
            style: _figures.copyWith(fontWeight: FontWeight.w700, color: color),
          ),
          TextSpan(text: ' vs ${against!.toLowerCase()}'),
        ],
      ),
    );
  }
}

// ── Breakdown ────────────────────────────────────────────────────────────────

class _BreakdownCard extends StatelessWidget {
  const _BreakdownCard({required this.b});

  final RevenueBreakdown b;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final base = b.grossSales <= 0 ? 1.0 : b.grossSales;
    double share(double v) => (v.abs() / base).clamp(0.0, 1.0);
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _CardTitle('Where the money went'),
          const SizedBox(height: 10),
          _MoneyRow(label: 'Gross sales', value: b.grossSales),
          _MoneyRow(
            label:
                b.couponsCount > 0
                    ? 'Coupons · ${AppFormat.count(b.couponsCount)} used'
                    : 'Coupons',
            value: -b.coupons,
            sign: '−',
            bar: share(b.coupons),
            barColor: t.warning,
          ),
          if (b.refundsDeductedSeparately)
            _MoneyRow(
              label: 'Refunds',
              value: -b.refunds,
              sign: '−',
              bar: share(b.refunds),
              barColor: t.error,
            )
          else if (b.refunds > 0)
            // Already netted into gross sales by the store; shown so the
            // figure isn't hidden, without pretending it's subtracted again.
            _MoneyRow(
              label: 'Refunds · already netted',
              value: -b.refunds,
              bar: share(b.refunds),
              barColor: t.error,
            ),
          _MoneyRow(label: 'Net revenue', value: b.netRevenue, emphasis: true),
          _MoneyRow(
            label: 'Shipping',
            value: b.shipping,
            sign: '+',
            bar: share(b.shipping),
            barColor: t.info,
          ),
          _MoneyRow(
            label: 'Taxes',
            value: b.taxes,
            sign: '+',
            bar: share(b.taxes),
            barColor: t.textSecondary,
          ),
          Divider(height: 18, color: t.border.withValues(alpha: 0.7)),
          _MoneyRow(label: 'Total sales', value: b.totalSales, emphasis: true),
        ],
      ),
    );
  }
}

class _MoneyRow extends StatelessWidget {
  const _MoneyRow({
    required this.label,
    required this.value,
    this.sign,
    this.bar,
    this.barColor,
    this.emphasis = false,
  });

  final String label;
  final double value;

  /// `−` or `+`, drawn in the margin so the column of figures stays aligned.
  final String? sign;

  /// This line's share of gross sales, 0–1, drawn as a thin bar underneath.
  final double? bar;
  final Color? barColor;
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final negative = value < 0;
    final amount = AppFormat.money(value.abs());
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox(
                width: 14,
                child: Text(
                  sign ?? '',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: t.textSecondary,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: emphasis ? FontWeight.w700 : FontWeight.w500,
                    color: emphasis ? t.textPrimary : t.textSecondary,
                  ),
                ),
              ),
              Text(
                negative ? '−$amount' : amount,
                style: _figures.copyWith(
                  fontSize: emphasis ? 16 : 14,
                  fontWeight: emphasis ? FontWeight.w800 : FontWeight.w600,
                  color: t.textPrimary,
                ),
              ),
            ],
          ),
          if (bar != null && bar! > 0) ...[
            const SizedBox(height: 5),
            Padding(
              padding: const EdgeInsets.only(left: 14),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: bar,
                  minHeight: 3,
                  backgroundColor: t.border.withValues(alpha: 0.35),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    (barColor ?? t.primary).withValues(alpha: 0.85),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Customers ────────────────────────────────────────────────────────────────

class _CustomersCard extends StatelessWidget {
  const _CustomersCard({required this.split});

  final CustomerSplit split;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final newColor = t.primary;
    final returningColor = t.info;
    final newShare = split.newShare;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardTitle(
            'Customers',
            trailing: Text(
              '${(newShare * 100).round()}% first-time',
              style: _figures.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: t.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 8,
              child: Row(
                children: [
                  Expanded(
                    flex: (newShare * 1000).round().clamp(0, 1000),
                    child: ColoredBox(color: newColor),
                  ),
                  Expanded(
                    flex: ((1 - newShare) * 1000).round().clamp(0, 1000),
                    child: ColoredBox(color: returningColor),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _LegendRow(
            color: newColor,
            label: 'New customers',
            orders: split.newOrders,
            revenue: split.newRevenue,
          ),
          const SizedBox(height: 8),
          _LegendRow(
            color: returningColor,
            label: 'Returning',
            orders: split.returningOrders,
            revenue: split.returningRevenue,
          ),
        ],
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.color,
    required this.label,
    required this.orders,
    required this.revenue,
  });

  final Color color;
  final String label;
  final int orders;
  final double revenue;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: t.textPrimary,
            ),
          ),
        ),
        Text(
          '${AppFormat.count(orders)} ${orders == 1 ? 'order' : 'orders'}',
          style: _figures.copyWith(fontSize: 13, color: t.textSecondary),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 88,
          child: Text(
            AppFormat.money(revenue),
            textAlign: TextAlign.right,
            style: _figures.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: t.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

// ── Top products ─────────────────────────────────────────────────────────────

class _TopProductsCard extends StatelessWidget {
  const _TopProductsCard({required this.products});

  final List<TopProduct> products;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return _Card(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _CardTitle('Top products'),
          const SizedBox(height: 4),
          for (var i = 0; i < products.length; i++) ...[
            if (i > 0)
              Divider(height: 1, color: t.border.withValues(alpha: 0.5)),
            _ProductRow(rank: i + 1, product: products[i]),
          ],
        ],
      ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({required this.rank, required this.product});

  final int rank;
  final TopProduct product;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final initial = product.name.isEmpty ? '?' : product.name[0].toUpperCase();
    final fallback = Container(
      alignment: Alignment.center,
      color: t.primary.withValues(alpha: dark ? 0.18 : 0.10),
      child: Text(
        initial,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: t.primary,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 18,
            child: Text(
              '$rank',
              style: _figures.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: t.textSecondary,
              ),
            ),
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 40,
              height: 40,
              child:
                  product.imageUrl == null
                      ? fallback
                      : CachedNetworkImage(
                        imageUrl: product.imageUrl!,
                        fit: BoxFit.cover,
                        placeholder: (_, __) => fallback,
                        errorWidget: (_, __, ___) => fallback,
                      ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: t.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${AppFormat.count(product.itemsSold)} sold · '
                  '${AppFormat.count(product.ordersCount)} '
                  '${product.ordersCount == 1 ? 'order' : 'orders'}',
                  style: _figures.copyWith(
                    fontSize: 12.5,
                    color: t.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            AppFormat.money(product.netRevenue),
            style: _figures.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: t.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Loading ──────────────────────────────────────────────────────────────────

/// Grey blocks in the shape of what's coming, so the page doesn't jump when
/// the figures land.
class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    Widget block(double height) => Container(
      height: height,
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.border.withValues(alpha: 0.5)),
      ),
    );
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: block(92)),
            const SizedBox(width: 12),
            Expanded(child: block(92)),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: block(92)),
            const SizedBox(width: 12),
            Expanded(child: block(92)),
          ],
        ),
        const SizedBox(height: 14),
        block(250),
      ],
    );
  }
}
