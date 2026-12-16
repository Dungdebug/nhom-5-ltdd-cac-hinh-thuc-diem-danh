import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../models/attendance_record.dart';
import '../models/user_account.dart';
import '../services/auth_storage_service.dart';

class AttendanceHistoryScreen extends StatefulWidget {
  final UserAccount currentUser;

  const AttendanceHistoryScreen({super.key, required this.currentUser});

  @override
  State<AttendanceHistoryScreen> createState() =>
      _AttendanceHistoryScreenState();
}

class _AttendanceHistoryScreenState extends State<AttendanceHistoryScreen> {
  final _storage = AuthStorageService();
  late Future<List<AttendanceRecord>> _recordsFuture;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  bool get _canViewAll =>
      widget.currentUser.isAdmin || widget.currentUser.isManager;

  void _reload() {
    setState(() {
      _recordsFuture = _storage.getAttendanceRecords(
        username: _canViewAll ? null : widget.currentUser.username,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final timeFormat = DateFormat('HH:mm - dd/MM/yyyy');

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _canViewAll
              ? 'Lịch sử điểm danh (Tất cả)'
              : 'Lịch sử điểm danh',
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
        ],
      ),
      body: FutureBuilder<List<AttendanceRecord>>(
        future: _recordsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final records = snapshot.data ?? [];
          if (records.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.history, size: 64, color: Colors.grey),
                    SizedBox(height: 12),
                    Text(
                      'Chưa có lượt điểm danh nào.',
                      style: TextStyle(fontSize: 16, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: records.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final r = records[index];
              final hasPhoto = r.checkInPhotoPath.isNotEmpty &&
                  File(r.checkInPhotoPath).existsSync();

              return Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.all(12),
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: hasPhoto
                        ? Image.file(
                            File(r.checkInPhotoPath),
                            width: 56,
                            height: 56,
                            fit: BoxFit.cover,
                          )
                        : Container(
                            width: 56,
                            height: 56,
                            color: Colors.green.withValues(alpha: 0.15),
                            child: const Icon(Icons.person, color: Colors.green),
                          ),
                  ),
                  title: Text(
                    r.sessionTitle,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Text('${r.fullName} (${r.studentCode})'),
                      Text(
                        r.checkOutTime != null
                            ? '${timeFormat.format(r.timestamp)} -> ${DateFormat('HH:mm').format(r.checkOutTime!)} (${r.workedHours.toStringAsFixed(2)}h)'
                            : 'Vào: ${timeFormat.format(r.timestamp)} • Chưa ra ca',
                        style: const TextStyle(fontSize: 12),
                      ),
                      if (r.verificationMethod.contains('OTP'))
                        Text(
                          'Mã 4 số${r.distanceMeters != null ? " • ${r.distanceMeters!.toStringAsFixed(1)} m" : ""}',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                  trailing: const Chip(
                    label: Text('Thành công'),
                    backgroundColor: Color(0xFFE8F5E9),
                    labelStyle: TextStyle(
                      color: Colors.green,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
