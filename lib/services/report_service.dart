import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'notification_service.dart';

/// Saves job reports and alerts administrators.
class ReportService {
  ReportService._();

  static const List<String> reasons = [
    'Fake or scam job',
    'Misleading information',
    'Inappropriate content',
    'Duplicate post',
    'Other',
  ];

  static Future<void> reportJob({
    required String jobId,
    required String jobTitle,
    required String reason,
  }) async {
    final user = FirebaseAuth.instance.currentUser;

    // STEP 1: Check authentication.
    if (user == null) {
      throw Exception('Please login to report a post.');
    }

    // STEP 2: Validate report details.
    if (jobId.trim().isEmpty || jobTitle.trim().isEmpty) {
      throw Exception('Invalid job details.');
    }

    if (!reasons.contains(reason)) {
      throw Exception('Please select a valid report reason.');
    }

    final db = FirebaseFirestore.instance;

    final reportId = '${jobId}_${user.uid}';

    final reportRef = db.collection('reports').doc(reportId);

    final jobRef = db.collection('jobs').doc(jobId);

    // STEP 3: Prevent duplicate reports using a transaction.
    await db.runTransaction((transaction) async {
      final existingReport = await transaction.get(reportRef);

      if (existingReport.exists) {
        final status =
            existingReport.data()?['status']?.toString() ?? 'open';

        if (status == 'dismissed' || status == 'resolved') {
          throw Exception(
            'Your report for this job has already been reviewed.',
          );
        }

        throw Exception(
          'You have already reported this job.',
        );
      }

      // Check whether the job still exists.
      final jobSnapshot = await transaction.get(jobRef);

      if (!jobSnapshot.exists) {
        throw Exception('This job is no longer available.');
      }

      final savedJobTitle =
          jobSnapshot.data()?['title']?.toString() ?? jobTitle;

      // Create a new report without overwriting existing reports.
      transaction.set(reportRef, {
        'jobId': jobId,
        'jobTitle': savedJobTitle,
        'reason': reason,
        'reporterId': user.uid,
        'status': 'open',
        'createdAt': FieldValue.serverTimestamp(),
      });
    });

    debugPrint('REPORT SAVED: $reportId');

    // STEP 4: Notify administrators.
    debugPrint('REPORT NOTIFICATION STARTED');

    await NotificationService.instance.notifyJobReported(
      jobId: jobId,
      jobTitle: jobTitle,
      reason: reason,
    );

    debugPrint('REPORT NOTIFICATION FUNCTION COMPLETED');
  }
}