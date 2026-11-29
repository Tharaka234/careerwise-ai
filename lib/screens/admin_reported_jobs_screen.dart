import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'admin_profile_screen.dart';
import '../services/notification_service.dart';

class AdminReportedJobsScreen extends StatefulWidget {
  const AdminReportedJobsScreen({super.key});

  @override
  State<AdminReportedJobsScreen> createState() => _AdminReportedJobsScreenState();
}

class _AdminReportedJobsScreenState extends State<AdminReportedJobsScreen> {
  final _db = FirebaseFirestore.instance;
  late final Future<bool> _access = _checkAdmin();
  String _filter = 'open';
  bool _busy = false;

  Future<bool> _checkAdmin() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return false;
    final doc = await _db.collection('admins').doc(uid).get();
    return doc.data()?['role'] == 'admin';
  }

  void _message(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _viewJob(String id) async {
    try {
      final doc = await _db.collection('jobs').doc(id).get();
      if (!mounted) return;
      final data = doc.data();
      await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(data?['title']?.toString() ?? 'Job unavailable'),
        content: Text(data == null ? 'This job no longer exists.' :
        ['company', 'location', 'jobType', 'salary', 'description']
            .map((key) => '$key: ${data[key] ?? "Not specified"}').join('\n\n')),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ));
    } catch (e) { _message('Unable to load job: $e'); }
  }

  Future<void> _review(QueryDocumentSnapshot<Map<String, dynamic>> report, bool remove) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text(remove ? 'Remove reported job?' : 'Dismiss report?'),
      content: Text(remove ? 'This permanently removes the job advertisement. Existing application documents are not deleted. This report will be marked resolved.' : 'Keep the job advertisement and mark this report dismissed.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(remove ? 'Remove' : 'Dismiss'))],
    ));
    if (!mounted || confirmed != true || _busy) return;
    setState(() => _busy = true);
    try {
      if (!await _checkAdmin()) throw StateError('Administrator access required');
      final uid = FirebaseAuth.instance.currentUser!.uid;
      await _db.runTransaction((tx) async {
        final current = await tx.get(report.reference);
        final data = current.data();
        if (data == null || data['status'] != 'open') throw StateError('Report is no longer open');
        final jobId = data['jobId'];
        if (remove) {
          if (jobId is! String || jobId.isEmpty || jobId.contains('/')) throw StateError('Invalid job ID');
          tx.delete(_db.collection('jobs').doc(jobId));
        }
        tx.update(report.reference, {
          'status': remove ? 'resolved' : 'dismissed',
          'reviewedAt': FieldValue.serverTimestamp(),
          'reviewedBy': uid,
        });
        NotificationService.instance.addReportReviewToTransaction(
          transaction: tx, reportId: report.id, reportData: data,
          adminUid: uid, removed: remove,
        );
      });
      _message(remove ? 'Job removed and report resolved' : 'Report dismissed');
    } catch (e) { _message('Unable to review report: $e'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: AdminThemeManager.isDarkMode,
    builder: (context, dark, _) {
      final bg = Color(dark ? 0xFF0A140F : 0xFFF0FDF4);
      final card = dark ? const Color(0xFF13231B) : Colors.white;
      final fg = Color(dark ? 0xFFF0FDF4 : 0xFF0F241B);
      final green = Color(dark ? 0xFF34D399 : 0xFF047857);
      final border = Color(dark ? 0xFF1E382A : 0xFFD1FAE5);
      return Theme(
        data: ThemeData(brightness: dark ? Brightness.dark : Brightness.light,
            colorSchemeSeed: const Color(0xFF059669), useMaterial3: true),
        child: Scaffold(
          backgroundColor: bg,
          body: SafeArea(child: FutureBuilder<bool>(future: _access, builder: (context, access) {
            if (access.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (access.hasError || access.data != true) {
              return Column(children: [
                Align(alignment: Alignment.centerLeft, child: BackButton(color: fg)),
                Expanded(child: Center(child: Text(access.hasError ? 'Access check failed: ${access.error}' : 'Administrator access required'))),
              ]);
            }
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _db.collection('reports').snapshots(),
              builder: (context, snapshot) {
                final all = snapshot.data?.docs ?? [];
                final docs = all.where((d) => d.data()['status'] == _filter).toList();
                int count(String status) => all.where((d) => d.data()['status'] == status).length;
                int time(QueryDocumentSnapshot<Map<String, dynamic>> d) {
                  final t = d.data()['createdAt'];
                  return t is Timestamp ? t.millisecondsSinceEpoch : 0;
                }
                docs.sort((a,b) => time(b).compareTo(time(a)));
                const statuses = ['open', 'dismissed', 'resolved'];
                String label(String status) => '${status[0].toUpperCase()}${status.substring(1)}';
                return CustomScrollView(slivers: [
                  SliverToBoxAdapter(child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 26),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
                          colors: [Color(0xFF064E3B), Color(0xFF059669), Color(0xFF10B981)]),
                      borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
                    ),
                    child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 850),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          IconButton(style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: .16)),
                              onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white)),
                        ]),
                        const SizedBox(height: 20),
                        const Row(children: [Icon(Icons.flag_outlined, color: Colors.white, size: 32), SizedBox(width: 12),
                          Expanded(child: Text('Reported Jobs', style: TextStyle(color: Colors.white, fontSize: 27, fontWeight: FontWeight.w800)))]),
                        const SizedBox(height: 8),
                        const Text('Review and manage reported job advertisements', style: TextStyle(color: Color(0xFFD1FAE5), fontSize: 14)),
                        const SizedBox(height: 22),
                        Row(children: statuses.map((status) => Expanded(child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Container(padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
                            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .16), borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: Colors.white.withValues(alpha: .24))),
                            child: Column(children: [Text(snapshot.hasData && !snapshot.hasError ? '${count(status)}' : '—',
                                style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 4), Text(label(status), textAlign: TextAlign.center,
                                  style: const TextStyle(color: Color(0xFFD1FAE5), fontSize: 11))]),
                          ),
                        ))).toList()),
                      ]),
                    )),
                  )),
                  SliverToBoxAdapter(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 850),
                    child: Padding(padding: const EdgeInsets.all(16), child: Wrap(spacing: 8, runSpacing: 8,
                        children: statuses.map((status) => ChoiceChip(
                          label: Text('${label(status)} (${count(status)})', style: TextStyle(color: _filter == status ? Colors.white : fg)),
                          selectedColor: const Color(0xFF059669), backgroundColor: card, checkmarkColor: Colors.white,
                          side: BorderSide(color: border), selected: _filter == status,
                          onSelected: (_) => setState(() => _filter = status),
                        )).toList()),
                    ),
                  ))),
                  if (_busy) const SliverToBoxAdapter(child: LinearProgressIndicator()),
                  if (snapshot.hasError || !snapshot.hasData || docs.isEmpty)
                    SliverFillRemaining(hasScrollBody: false, child: Center(child: Padding(padding: const EdgeInsets.all(24),
                      child: snapshot.hasError ? Text('Unable to load reports: ${snapshot.error}', textAlign: TextAlign.center)
                          : !snapshot.hasData ? const CircularProgressIndicator()
                          : Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.flag_outlined, size: 48, color: green),
                        const SizedBox(height: 12), Text('No reports in this category', style: TextStyle(color: fg))]),
                    )))
                  else SliverList(delegate: SliverChildBuilderDelegate((context, index) {
                    final report = docs[index]; final data = report.data();
                    final jobId = data['jobId']?.toString() ?? '';
                    final date = data['createdAt'];
                    final status = data['status']?.toString() ?? 'open';
                    final statusColor = status == 'open' ? (dark ? const Color(0xFFFBBF24) : const Color(0xFFB45309)) : green;
                    return Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 850),
                      child: Container(width: double.infinity, margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(22),
                            border: Border.all(color: border), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: dark ? .22 : .04), blurRadius: 14, offset: const Offset(0, 5))]),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: Colors.redAccent.withValues(alpha: .12), borderRadius: BorderRadius.circular(14)),
                              child: const Icon(Icons.flag_outlined, color: Colors.redAccent)), const SizedBox(width: 12),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(data['jobTitle']?.toString() ?? 'Unknown job', style: TextStyle(color: fg, fontSize: 18, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 5), Text(status == 'open' ? 'Pending review' : label(status), style: TextStyle(color: statusColor, fontWeight: FontWeight.w600)),
                            ]))]),
                          const SizedBox(height: 16),
                          Container(width: double.infinity, padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('Report reason', style: TextStyle(color: green, fontSize: 12)), const SizedBox(height: 5),
                                Text(data['reason']?.toString() ?? 'Not specified', style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                                if (date is Timestamp) ...[const SizedBox(height: 8), Text('Reported: ${date.toDate().toLocal().toString().split('.').first}', style: TextStyle(color: fg, fontSize: 12))],
                              ])),
                          const SizedBox(height: 14),
                          SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: jobId.isEmpty ? null : () => _viewJob(jobId), icon: const Icon(Icons.visibility_outlined), label: const Text('View Job Details'))),
                          if (status == 'open') ...[
                            const SizedBox(height: 8),
                            LayoutBuilder(builder: (context, constraints) {
                              final dismiss = OutlinedButton(onPressed: _busy ? null : () => _review(report, false), child: const Text('Dismiss Report'));
                              final remove = FilledButton(onPressed: _busy ? null : () => _review(report, true), style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB91C1C), foregroundColor: Colors.white), child: const Text('Remove Job'));
                              return constraints.maxWidth < 340 ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [dismiss, const SizedBox(height: 8), remove])
                                  : Row(children: [Expanded(child: dismiss), const SizedBox(width: 10), Expanded(child: remove)]);
                            }),
                          ],
                        ]),
                      ),
                    ));
                  }, childCount: docs.length)),
                  const SliverToBoxAdapter(child: SizedBox(height: 20)),
                ]);
              },
            );
          })),
        ),
      );
    },
  );
}
