import 'package:flutter/material.dart';
import '../../../utils/nav_helper.dart';
import '../services/lms_api_service.dart';
import '../widgets/lms_palette.dart';
import 'lms_paper_builder_view.dart';
import 'lms_question_bank_view.dart';

class ExamPaperBuilderScreen extends StatefulWidget {
  final String? examId;
  final Map<String, dynamic>? filters;
  const ExamPaperBuilderScreen({super.key, this.examId, this.filters});

  @override
  State<ExamPaperBuilderScreen> createState() => _ExamPaperBuilderScreenState();
}

class _ExamPaperBuilderScreenState extends State<ExamPaperBuilderScreen> {
  Map<String, dynamic>? _filters;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.filters != null) {
      _filters = widget.filters;
    } else {
      _loadFilters();
    }
  }

  Future<void> _loadFilters() async {
    try {
      final f = await LmsApiService.instance.getFilters();
      if (mounted) setState(() => _filters = f);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = LmsPalette.of(context);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: (shouldShowScreenBackButton(context) && canPopRoute(context))
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => Navigator.of(context).maybePop(),
              )
            : null,
        backgroundColor: p.surface,
        foregroundColor: p.text,
        elevation: 0,
        title: const Text('Assessment & Paper Builder'),
      ),
      body: _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Failed to load assessment filters: $_error', style: TextStyle(color: p.danger)),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () {
                      setState(() => _error = null);
                      _loadFilters();
                    },
                    child: const Text('Retry'),
                  ),
                ],
              ),
            )
          : _filters == null
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: StudioPaperQuizBuilderView(
                    filters: {
                      ..._filters!,
                      if (widget.examId != null && widget.examId!.isNotEmpty) 'exam_id': widget.examId,
                    },
                  ),
                ),
    );
  }
}

class QuestionBankScreen extends StatefulWidget {
  final Map<String, dynamic>? filters;
  const QuestionBankScreen({super.key, this.filters});

  @override
  State<QuestionBankScreen> createState() => _QuestionBankScreenState();
}

class _QuestionBankScreenState extends State<QuestionBankScreen> {
  Map<String, dynamic>? _filters;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.filters != null) {
      _filters = widget.filters;
    } else {
      _loadFilters();
    }
  }

  Future<void> _loadFilters() async {
    try {
      final f = await LmsApiService.instance.getFilters();
      if (mounted) setState(() => _filters = f);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = LmsPalette.of(context);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: (shouldShowScreenBackButton(context) && canPopRoute(context))
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => Navigator.of(context).maybePop(),
              )
            : null,
        backgroundColor: p.surface,
        foregroundColor: p.text,
        elevation: 0,
        title: const Text('Assessment Question Bank'),
      ),
      body: _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Failed to load Question Bank: $_error', style: TextStyle(color: p.danger)),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () {
                      setState(() => _error = null);
                      _loadFilters();
                    },
                    child: const Text('Retry'),
                  ),
                ],
              ),
            )
          : _filters == null
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: StudioQuestionBankV2View(filters: _filters!),
                ),
    );
  }
}
