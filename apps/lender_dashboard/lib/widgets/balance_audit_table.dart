import 'package:material_ui/material_ui.dart';
import '../models/case_models.dart';
import '../theme/app_theme.dart';

class BalanceAuditTable extends StatelessWidget {
  final List<BalanceAuditRow> rows;
  final bool mathAuditPassed;

  const BalanceAuditTable({
    super.key,
    required this.rows,
    required this.mathAuditPassed,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Text(
                      'RUNNING BALANCE ARITHMETIC AUDIT',
                      style: AppTypography.mono(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: mathAuditPassed
                            ? AppColors.emeraldLight
                            : AppColors.crimsonLight,
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(
                          color: mathAuditPassed
                              ? AppColors.emerald.withValues(alpha: 0.3)
                              : AppColors.crimson.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Text(
                        mathAuditPassed
                            ? 'ARITHMETIC VERIFIED'
                            : 'MATH FORGERY DETECTED',
                        style: AppTypography.mono(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: mathAuditPassed
                              ? AppColors.emerald
                              : AppColors.crimson,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  '${rows.length} transactions audited',
                  style: AppTypography.mono(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),

          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'No extracted transactions to audit.',
                  style: AppTypography.sans(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 800),
                child: DataTable(
                  horizontalMargin: 16,
                  columnSpacing: 20,
                  headingRowHeight: 38,
                  dataRowMinHeight: 40,
                  dataRowMaxHeight: 46,
                  headingRowColor: WidgetStateProperty.all(AppColors.canvas),
                  columns: [
                    DataColumn(
                      label: Text(
                        '#',
                        style: AppTypography.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    DataColumn(
                      label: Text(
                        'DATE',
                        style: AppTypography.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    DataColumn(
                      label: Text(
                        'DESCRIPTION',
                        style: AppTypography.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    DataColumn(
                      numeric: true,
                      label: Text(
                        'DEBIT (₹)',
                        style: AppTypography.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    DataColumn(
                      numeric: true,
                      label: Text(
                        'CREDIT (₹)',
                        style: AppTypography.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    DataColumn(
                      numeric: true,
                      label: Text(
                        'STATED (₹)',
                        style: AppTypography.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    DataColumn(
                      numeric: true,
                      label: Text(
                        'EXPECTED (₹)',
                        style: AppTypography.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    DataColumn(
                      label: Text(
                        'STATUS',
                        style: AppTypography.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                  rows: rows.map((r) {
                    final isDebit = r.transactionType.toUpperCase() == 'DEBIT';
                    final isBroken = !r.isMathValid;

                    return DataRow(
                      color: WidgetStateProperty.all(
                        isBroken ? AppColors.crimsonLight : Colors.transparent,
                      ),
                      cells: [
                        DataCell(
                          Text(
                            r.rowIndex.toString(),
                            style: AppTypography.mono(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            r.date,
                            style: AppTypography.mono(fontSize: 11),
                          ),
                        ),
                        DataCell(
                          Text(
                            r.description,
                            style: AppTypography.sans(
                              fontSize: 12,
                              fontWeight: isBroken ? FontWeight.w600 : FontWeight.w400,
                              color: isBroken ? AppColors.crimson : AppColors.textPrimary,
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            isDebit ? Formatters.inr(r.amount, true) : '—',
                            style: AppTypography.mono(
                              fontSize: 11,
                              color: isDebit ? AppColors.textPrimary : AppColors.textTertiary,
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            !isDebit ? Formatters.inr(r.amount, true) : '—',
                            style: AppTypography.mono(
                              fontSize: 11,
                              color: !isDebit ? AppColors.emerald : AppColors.textTertiary,
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            Formatters.inr(r.reportedBalance, true),
                            style: AppTypography.mono(
                              fontSize: 11,
                              fontWeight: isBroken ? FontWeight.w700 : FontWeight.w500,
                              color: isBroken ? AppColors.crimson : AppColors.textPrimary,
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            Formatters.inr(r.calculatedBalance, true),
                            style: AppTypography.mono(
                              fontSize: 11,
                              color: isBroken ? AppColors.textSecondary : AppColors.textPrimary,
                            ),
                          ),
                        ),
                        DataCell(
                          isBroken
                              ? Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.crimson,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Text(
                                    'Δ ${Formatters.inr(r.discrepancy.abs())}',
                                    style: AppTypography.mono(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                )
                              : Text(
                                  'OK',
                                  style: AppTypography.mono(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.emerald,
                                  ),
                                ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
