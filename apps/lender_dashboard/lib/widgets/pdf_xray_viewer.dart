import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import '../config/api_config.dart';
import '../models/case_models.dart';
import '../theme/app_theme.dart';

class PdfXrayViewer extends StatefulWidget {
  final ForensicPdfReport? report;

  const PdfXrayViewer({super.key, required this.report});

  @override
  State<PdfXrayViewer> createState() => _PdfXrayViewerState();
}

class _PdfXrayViewerState extends State<PdfXrayViewer> {
  int _selectedPageIndex = 0;
  late final TransformationController _transformationController;

  @override
  void initState() {
    super.initState();
    _transformationController = TransformationController();
  }

  @override
  void dispose() {
    _transformationController.dispose();
    super.dispose();
  }

  void _zoomIn() {
    final matrix = _transformationController.value.clone();
    matrix.scaleByDouble(1.25, 1.25, 1.0, 1.0);
    _transformationController.value = matrix;
  }

  void _zoomOut() {
    final matrix = _transformationController.value.clone();
    matrix.scaleByDouble(0.8, 0.8, 1.0, 1.0);
    _transformationController.value = matrix;
  }

  void _resetZoom() {
    _transformationController.value = Matrix4.identity();
  }

  @override
  Widget build(BuildContext context) {
    final rep = widget.report;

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
                      'PDF FORENSIC X-RAY',
                      style: AppTypography.mono(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (rep != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: rep.tamperingDetected
                              ? AppColors.crimsonLight
                              : AppColors.emeraldLight,
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(
                            color: rep.tamperingDetected
                                ? AppColors.crimson.withValues(alpha: 0.3)
                                : AppColors.emerald.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(
                          rep.tamperingDetected ? 'TAMPERING DETECTED' : 'PRISTINE',
                          style: AppTypography.mono(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: rep.tamperingDetected
                                ? AppColors.crimson
                                : AppColors.emerald,
                          ),
                        ),
                      ),
                  ],
                ),
                Row(
                  children: [
                    if (rep != null && rep.annotatedPages.isNotEmpty) ...[
                      InkWell(
                        onTap: _zoomIn,
                        borderRadius: BorderRadius.circular(3),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            border: Border.all(color: AppColors.border),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: const Icon(Icons.zoom_in, size: 16, color: AppColors.textPrimary),
                        ),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: _zoomOut,
                        borderRadius: BorderRadius.circular(3),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            border: Border.all(color: AppColors.border),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: const Icon(Icons.zoom_out, size: 16, color: AppColors.textPrimary),
                        ),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: _resetZoom,
                        borderRadius: BorderRadius.circular(3),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          decoration: BoxDecoration(
                            border: Border.all(color: AppColors.border),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: Text(
                            'RESET',
                            style: AppTypography.mono(fontSize: 10, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (rep != null && rep.annotatedPages.length > 1)
                      Row(
                        children: List.generate(
                          rep.annotatedPages.length,
                          (idx) => InkWell(
                            onTap: () => setState(() => _selectedPageIndex = idx),
                            child: Container(
                              margin: const EdgeInsets.only(left: 4),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: _selectedPageIndex == idx
                                    ? AppColors.textPrimary
                                    : AppColors.canvas,
                                borderRadius: BorderRadius.circular(3),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Text(
                                'P${idx + 1}',
                                style: AppTypography.mono(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: _selectedPageIndex == idx
                                      ? Colors.white
                                      : AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),

          // Content body
          if (rep == null)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text(
                  'No bank statement PDF uploaded yet.',
                  style: AppTypography.sans(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            )
          else ...[
            // Zoomable X-Ray Viewer
            Container(
              height: 380,
              width: double.infinity,
              color: const Color(0xFF18181B), // dark inspection backdrop
              child: rep.annotatedPages.isEmpty
                  ? Center(
                      child: Text(
                        'No annotated visual pages generated',
                        style: AppTypography.mono(
                          fontSize: 12,
                          color: Colors.white60,
                        ),
                      ),
                    )
                  : ClipRect(
                      child: InteractiveViewer(
                        transformationController: _transformationController,
                        minScale: 0.5,
                        maxScale: 5.0,
                        boundaryMargin: const EdgeInsets.all(40),
                        child: Center(
                          child: _buildAnnotatedImage(
                            rep.annotatedPages[_selectedPageIndex.clamp(
                              0,
                              rep.annotatedPages.length - 1,
                            )],
                          ),
                        ),
                      ),
                    ),
            ),
            const Divider(height: 1, color: AppColors.border),

            // Findings metadata panel
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _metadataRow('FILE', rep.fileName),
                  const SizedBox(height: 6),
                  _metadataRow('SHA-256', rep.sha256),
                  const SizedBox(height: 6),
                  _metadataRow(
                    'PRODUCER',
                    rep.pdfProducer.isEmpty ? 'Not specified' : rep.pdfProducer,
                    statusText: rep.producerCheckPassed ? 'MATCHED' : 'UNRECOGNIZED',
                    isOk: rep.producerCheckPassed,
                  ),
                  const SizedBox(height: 6),
                  _metadataRow(
                    'TAMPER SCORE',
                    '${rep.riskScore.toStringAsFixed(1)} / 100',
                    isOk: rep.riskScore < 40,
                  ),
                  if (rep.fontOutliers.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'FONT ANOMALIES & OVERLAYS (${rep.fontOutliers.length})',
                      style: AppTypography.mono(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.crimson,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: AppColors.canvas,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: rep.fontOutliers.length,
                        separatorBuilder: (context, index) =>
                            const Divider(height: 1, color: AppColors.border),
                        itemBuilder: (context, i) {
                          final f = rep.fontOutliers[i];
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 4, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.crimsonLight,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                  child: Text(
                                    'P${f.page}',
                                    style: AppTypography.mono(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.crimson,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '"${f.text}"',
                                        style: AppTypography.mono(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        'Font: ${f.fontName} (${f.fontSize} pt) • BBox: [${f.bbox.map((v) => v.toStringAsFixed(1)).join(", ")}]',
                                        style: AppTypography.mono(
                                          fontSize: 10,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAnnotatedImage(String source) {
    if (source.startsWith('data:image/png;base64,')) {
      final base64Data = source.substring('data:image/png;base64,'.length);
      return Image.memory(
        base64Decode(base64Data),
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) => _errorPlaceholder(),
      );
    }

    final resolved = ApiConfig.instance.resolveUrl(source);
    return Image.network(
      resolved,
      fit: BoxFit.contain,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return const Center(
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: Colors.white38,
          ),
        );
      },
      errorBuilder: (context, error, stackTrace) => _errorPlaceholder(),
    );
  }

  Widget _errorPlaceholder() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.broken_image_outlined, color: Colors.white38, size: 36),
          const SizedBox(height: 8),
          Text(
            'Unable to load annotated inspection render',
            style: AppTypography.mono(fontSize: 11, color: Colors.white60),
          ),
        ],
      ),
    );
  }

  Widget _metadataRow(String label, String value,
      {String? statusText, bool? isOk}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(
            label,
            style: AppTypography.mono(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: AppTypography.mono(
              fontSize: 11,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        if (statusText != null) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: isOk == true ? AppColors.emeraldLight : AppColors.crimsonLight,
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              statusText,
              style: AppTypography.mono(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: isOk == true ? AppColors.emerald : AppColors.crimson,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
