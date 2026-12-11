import 'package:flutter/material.dart';

class ExamPaperBuilderScreen extends StatelessWidget {
  final String? examId;
  const ExamPaperBuilderScreen({super.key, this.examId});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Corporate Certification Assessment Builder')),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Use the integrated L&D Studio Quiz & Certification builder tab to configure corporate training assessments.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

class QuestionBankScreen extends StatelessWidget {
  const QuestionBankScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Corporate Assessment Question Bank')),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Use the Question Bank v2 tab in L&D Studio to manage corporate skill-check & compliance questions.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
