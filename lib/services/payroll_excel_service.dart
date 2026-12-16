import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../models/attendance_record.dart';
import '../models/payroll_models.dart';
import '../models/user_account.dart';

class ExcelExportResult {
  final String filePath;
  final String displayLocation;
  final String fileName;

  const ExcelExportResult({
    required this.filePath,
    required this.displayLocation,
    required this.fileName,
  });
}

class PayrollExcelService {
  PayrollExcelService._();

  static final PayrollExcelService instance = PayrollExcelService._();

  static const MethodChannel _channel = MethodChannel(
    'com.example.demo_app_diem_danh/device_context',
  );

  static const String xlsxMimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  String formatPeriodKey(PayrollFilterMode mode, DateTime date) {
    switch (mode) {
      case PayrollFilterMode.day:
        return DateFormat('yyyy-MM-dd').format(date);
      case PayrollFilterMode.month:
        return DateFormat('yyyy-MM').format(date);
      case PayrollFilterMode.year:
        return DateFormat('yyyy').format(date);
    }
  }

  String formatPeriodDisplay(PayrollFilterMode mode, DateTime date) {
    switch (mode) {
      case PayrollFilterMode.day:
        return DateFormat('dd/MM/yyyy').format(date);
      case PayrollFilterMode.month:
        return 'Tháng ${DateFormat('MM/yyyy').format(date)}';
      case PayrollFilterMode.year:
        return 'Năm ${DateFormat('yyyy').format(date)}';
    }
  }

  bool matchesFilter(DateTime recordDate, PayrollFilterMode mode, DateTime selected) {
    switch (mode) {
      case PayrollFilterMode.day:
        return recordDate.year == selected.year &&
            recordDate.month == selected.month &&
            recordDate.day == selected.day;
      case PayrollFilterMode.month:
        return recordDate.year == selected.year &&
            recordDate.month == selected.month;
      case PayrollFilterMode.year:
        return recordDate.year == selected.year;
    }
  }

  List<EmployeePayrollSummary> calculatePayroll({
    required List<AttendanceRecord> allRecords,
    required List<UserAccount> allAccounts,
    required PayrollFilterMode mode,
    required DateTime selectedDate,
    required PayrollConfig config,
  }) {
    final accountMap = <String, UserAccount>{
      for (final a in allAccounts) a.username.toLowerCase(): a,
    };

    final filtered = allRecords
        .where((r) => matchesFilter(r.timestamp, mode, selectedDate))
        .toList();

    final grouped = <String, List<AttendanceRecord>>{};
    for (final r in filtered) {
      grouped.putIfAbsent(r.username.toLowerCase(), () => []).add(r);
    }

    final summaries = <EmployeePayrollSummary>[];
    final stdHours = config.standardHoursPerDay <= 0
        ? 8.0
        : config.standardHoursPerDay;
    final otMult = config.overtimeMultiplier <= 0
        ? 1.5
        : config.overtimeMultiplier;

    for (final entry in grouped.entries) {
      final records = entry.value
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      final acc = accountMap[entry.key];
      final sample = records.first;
      final rate = acc?.hourlyRate ?? sample.hourlyRate;

      var validDays = 0;
      var missingCheckOut = 0;
      var otpCount = 0;
      var manualCount = 0;
      var regularHours = 0.0;
      var overtimeHours = 0.0;

      for (final r in records) {
        if (r.verificationMethod.contains('OTP')) otpCount++;
        if (r.isManualEdited) manualCount++;

        if (!r.hasValidCheckOut) {
          missingCheckOut++;
          continue;
        }
        validDays++;
        final h = r.workedHours;
        final reg = h > stdHours ? stdHours : h;
        final ot = h > stdHours ? (h - stdHours) : 0.0;
        regularHours += reg;
        overtimeHours += ot;
      }

      regularHours = _round2(regularHours);
      overtimeHours = _round2(overtimeHours);
      final totalWorkdays = _round2((regularHours + overtimeHours * otMult) / stdHours);
      final regularPay = (regularHours * rate).roundToDouble();
      final overtimePay = (overtimeHours * rate * otMult).roundToDouble();
      final totalPay = regularPay + overtimePay;

      summaries.add(
        EmployeePayrollSummary(
          username: sample.username,
          fullName: acc?.fullName ?? sample.fullName,
          studentCode: acc?.studentCode ?? sample.studentCode,
          role: acc?.role ?? 'Công nhân / Sinh viên',
          hourlyRate: rate,
          validDays: validDays,
          missingCheckOutCount: missingCheckOut,
          otpUsedCount: otpCount,
          manualEditCount: manualCount,
          regularHours: regularHours,
          overtimeHours: overtimeHours,
          totalWorkdays: totalWorkdays,
          regularPay: regularPay,
          overtimePay: overtimePay,
          totalPay: totalPay,
          records: records,
        ),
      );
    }

    summaries.sort((a, b) => b.totalPay.compareTo(a.totalPay));
    return summaries;
  }

  /// Tạo file Excel .xlsx chuẩn OpenXML (2 sheet: Thong_ke_luong & Chi_tiet_cham_cong)
  Uint8List buildXlsxBytes({
    required List<EmployeePayrollSummary> summaries,
    required PayrollConfig config,
    required String periodLabel,
  }) {
    final sheet1Xml = _buildSummarySheetXml(summaries, config, periodLabel);
    final sheet2Xml = _buildDetailSheetXml(summaries);

    final archive = Archive();
    void addXml(String path, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }

    addXml('[Content_Types].xml', _contentTypesXml);
    addXml('_rels/.rels', _rootRelsXml);
    addXml('xl/workbook.xml', _workbookXml);
    addXml('xl/_rels/workbook.xml.rels', _workbookRelsXml);
    addXml('xl/styles.xml', _stylesXml);
    addXml('xl/worksheets/sheet1.xml', sheet1Xml);
    addXml('xl/worksheets/sheet2.xml', sheet2Xml);

    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  Future<ExcelExportResult> exportPayrollToExcel({
    required List<EmployeePayrollSummary> summaries,
    required PayrollConfig config,
    required PayrollFilterMode mode,
    required DateTime selectedDate,
  }) async {
    final periodKey = formatPeriodKey(mode, selectedDate);
    final periodLabel = formatPeriodDisplay(mode, selectedDate);
    final bytes = buildXlsxBytes(
      summaries: summaries,
      config: config,
      periodLabel: periodLabel,
    );

    final safeKey = periodKey.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final fileName =
        'BangLuong_${safeKey}_${DateTime.now().millisecondsSinceEpoch}.xlsx';

    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'saveExcelFile',
      {
        'bytes': bytes,
        'fileName': fileName,
      },
    );

    if (raw == null) {
      throw Exception('Không nhận được phản hồi lưu file Excel từ thiết bị.');
    }

    return ExcelExportResult(
      filePath: raw['filePath'] as String,
      displayLocation: raw['displayLocation'] as String? ?? fileName,
      fileName: fileName,
    );
  }

  Future<void> shareExcelFile(ExcelExportResult result) async {
    await _channel.invokeMethod('shareFile', {
      'filePath': result.filePath,
      'mimeType': xlsxMimeType,
      'title': 'Chia sẻ bảng lương ${result.fileName}',
    });
  }

  String _buildSummarySheetXml(
    List<EmployeePayrollSummary> summaries,
    PayrollConfig config,
    String periodLabel,
  ) {
    final sb = StringBuffer();
    sb.write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>');
    sb.write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">');
    sb.write('<cols>');
    const widths = [6, 14, 24, 18, 12, 12, 12, 14, 15, 18, 30];
    for (var i = 0; i < widths.length; i++) {
      sb.write('<col min="${i + 1}" max="${i + 1}" width="${widths[i]}" customWidth="1"/>');
    }
    sb.write('</cols>');
    sb.write('<sheetData>');

    // Dòng 1: Tiêu đề
    sb.write(_buildRow(1, [
      _strCell('A1', 'BẢNG THỐNG KÊ CÔNG & LƯƠNG - $periodLabel (Chuẩn ${config.standardHoursPerDay}h/công, Tăng ca ${config.overtimeMultiplier}x)', style: 1),
    ]));

    // Dòng 3: Header
    final headers = [
      'STT',
      'Mã NV/SV',
      'Họ và tên',
      'Vai trò',
      'Số ca đủ giờ',
      'Giờ chuẩn',
      'Giờ tăng ca',
      'Tổng giờ làm',
      'Đơn giá (VNĐ/h)',
      'Tổng lương (VNĐ)',
      'Ghi chú / Cảnh báo',
    ];
    sb.write(_buildRow(3, [
      for (var i = 0; i < headers.length; i++)
        _strCell('${_colLetter(i)}3', headers[i], style: 2),
    ]));

    var rowNum = 4;
    var sumHours = 0.0;
    var sumPay = 0.0;

    for (var i = 0; i < summaries.length; i++) {
      final s = summaries[i];
      sumHours += s.totalHours;
      sumPay += s.totalPay;
      final st = s.hasWarnings ? 4 : 3;

      sb.write(_buildRow(rowNum, [
        _numCell('A$rowNum', i + 1, style: st),
        _strCell('B$rowNum', s.studentCode, style: st),
        _strCell('C$rowNum', s.fullName, style: st),
        _strCell('D$rowNum', s.role, style: st),
        _numCell('E$rowNum', s.validDays, style: st),
        _numCell('F$rowNum', s.regularHours, style: st),
        _numCell('G$rowNum', s.overtimeHours, style: st),
        _numCell('H$rowNum', _round2(s.totalHours), style: st),
        _numCell('I$rowNum', s.hourlyRate, style: st),
        _numCell('J$rowNum', s.totalPay, style: st),
        _strCell('K$rowNum', s.warningNote, style: st),
      ]));
      rowNum++;
    }

    // Dòng tổng cộng
    sb.write(_buildRow(rowNum, [
      _strCell('A$rowNum', '', style: 2),
      _strCell('B$rowNum', 'TỔNG CỘNG', style: 2),
      _strCell('C$rowNum', '${summaries.length} nhân sự', style: 2),
      _strCell('D$rowNum', '', style: 2),
      _strCell('E$rowNum', '', style: 2),
      _strCell('F$rowNum', '', style: 2),
      _strCell('G$rowNum', '', style: 2),
      _numCell('H$rowNum', _round2(sumHours), style: 2),
      _strCell('I$rowNum', '', style: 2),
      _numCell('J$rowNum', sumPay, style: 2),
      _strCell('K$rowNum', '', style: 2),
    ]));

    sb.write('</sheetData>');
    sb.write('<mergeCells count="1"><mergeCell ref="A1:K1"/></mergeCells>');
    sb.write('</worksheet>');
    return sb.toString();
  }

  String _buildDetailSheetXml(List<EmployeePayrollSummary> summaries) {
    final dateFmt = DateFormat('dd/MM/yyyy');
    final timeFmt = DateFormat('HH:mm:ss');

    final sb = StringBuffer();
    sb.write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>');
    sb.write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">');
    sb.write('<cols>');
    const widths = [13, 14, 24, 24, 12, 12, 12, 18, 28];
    for (var i = 0; i < widths.length; i++) {
      sb.write('<col min="${i + 1}" max="${i + 1}" width="${widths[i]}" customWidth="1"/>');
    }
    sb.write('</cols>');
    sb.write('<sheetData>');

    final headers = [
      'Ngày',
      'Mã NV/SV',
      'Họ và tên',
      'Phiên chấm công',
      'Giờ vào',
      'Giờ ra',
      'Số giờ làm',
      'Phương thức',
      'Ghi chú',
    ];
    sb.write(_buildRow(1, [
      for (var i = 0; i < headers.length; i++)
        _strCell('${_colLetter(i)}1', headers[i], style: 2),
    ]));

    var rowNum = 2;
    for (final s in summaries) {
      for (final r in s.records) {
        final warn = !r.hasValidCheckOut ||
            r.verificationMethod.contains('OTP') ||
            r.isManualEdited;
        final st = warn ? 4 : 3;

        final notes = <String>[];
        if (!r.hasValidCheckOut) notes.add('Thiếu giờ ra');
        if (r.isManualEdited) notes.add('Sửa thủ công');
        if (r.note != null && r.note!.trim().isNotEmpty) notes.add(r.note!);

        sb.write(_buildRow(rowNum, [
          _strCell('A$rowNum', dateFmt.format(r.timestamp), style: st),
          _strCell('B$rowNum', s.studentCode, style: st),
          _strCell('C$rowNum', s.fullName, style: st),
          _strCell('D$rowNum', r.sessionTitle, style: st),
          _strCell('E$rowNum', timeFmt.format(r.timestamp), style: st),
          _strCell(
            'F$rowNum',
            r.checkOutTime != null ? timeFmt.format(r.checkOutTime!) : 'Chưa chấm ra',
            style: st,
          ),
          _numCell('G$rowNum', _round2(r.workedHours), style: st),
          _strCell('H$rowNum', r.verificationMethod, style: st),
          _strCell('I$rowNum', notes.isEmpty ? 'Hợp lệ' : notes.join('; '), style: st),
        ]));
        rowNum++;
      }
    }

    sb.write('</sheetData></worksheet>');
    return sb.toString();
  }

  String _buildRow(int rowNum, List<String> cells) {
    return '<row r="$rowNum">${cells.join()}</row>';
  }

  String _strCell(String ref, String value, {int style = 0}) {
    return '<c r="$ref" t="inlineStr" s="$style"><is><t>${_escapeXml(value)}</t></is></c>';
  }

  String _numCell(String ref, num value, {int style = 0}) {
    return '<c r="$ref" s="$style"><v>$value</v></c>';
  }

  String _colLetter(int index) => String.fromCharCode(65 + index);

  String _escapeXml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  double _round2(double v) => (v * 100).round() / 100.0;

  static const String _contentTypesXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '</Types>';

  static const String _rootRelsXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';

  static const String _workbookXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheets>'
      '<sheet name="Thong_ke_luong" sheetId="1" r:id="rId1"/>'
      '<sheet name="Chi_tiet_cham_cong" sheetId="2" r:id="rId2"/>'
      '</sheets>'
      '</workbook>';

  static const String _workbookRelsXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>'
      '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '</Relationships>';

  // Styles: 0=default, 1=title bold, 2=header navy/white bold, 3=normal border, 4=warning light-yellow border
  static const String _stylesXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<fonts count="3">'
      '<font><sz val="11"/><name val="Calibri"/></font>'
      '<font><b/><sz val="13"/><name val="Calibri"/></font>'
      '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
      '</fonts>'
      '<fills count="4">'
      '<fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FF1F4E78"/></patternFill></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FFFFF2CC"/></patternFill></fill>'
      '</fills>'
      '<borders count="2">'
      '<border><left/><right/><top/><bottom/><diagonal/></border>'
      '<border><left style="thin"/><right style="thin"/><top style="thin"/><bottom style="thin"/><diagonal/></border>'
      '</borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="5">'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="center"/></xf>'
      '<xf numFmtId="0" fontId="2" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center"/></xf>'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1"/>'
      '<xf numFmtId="0" fontId="0" fillId="3" borderId="1" xfId="0" applyFill="1" applyBorder="1"/>'
      '</cellXfs>'
      '</styleSheet>';
}
