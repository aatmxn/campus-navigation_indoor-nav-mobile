import 'dart:async';
import 'dart:io';
<<<<<<< HEAD
import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:csv/csv.dart';

void main() => runApp(MaterialApp(home: SensorLogger()));

class SensorLogger extends StatefulWidget {
  @override
  _SensorLoggerState createState() => _SensorLoggerState();
}

class _SensorLoggerState extends State<SensorLogger> {
  bool recording = false;
  List<List<dynamic>> rows = [];
  List<StreamSubscription> subs = [];
  
  double mx=0, my=0, mz=0, ax=0, ay=0, az=0, gx=0, gy=0, gz=0;

  // --- HELPER FOR ACCESSIBLE PATH ---
  Future<String> _getExportPath() async {
    Directory? directory;
    try {
      if (Platform.isAndroid) {
        // Points to /sdcard/Documents which ADB can see easily
        directory = Directory('/sdcard/Documents');
      } else {
        directory = await getApplicationDocumentsDirectory();
      }
    } catch (e) {
      print("Directory error: $e");
      directory = await getApplicationDocumentsDirectory();
    }

    final path = '${directory.path}/sensor_logs';
    final folder = Directory(path);
    if (!await folder.exists()) {
      await folder.create(recursive: true);
    }
    return path;
  }

  void startRecording() {
    rows = [['timestamp','mag_x','mag_y','mag_z',
              'acc_x','acc_y','acc_z','gyro_x','gyro_y','gyro_z']];
    
    subs.add(magnetometerEventStream().listen((e) {
      mx=e.x; my=e.y; mz=e.z;
    }));
    subs.add(accelerometerEventStream().listen((e) {
      ax=e.x; ay=e.y; az=e.z;
    }));
    subs.add(gyroscopeEventStream().listen((e) {
      gx=e.x; gy=e.y; gz=e.z;
    }));

    // Log every 200ms for better accuracy (Oreo recommendation)
    subs.add(Stream.periodic(Duration(milliseconds: 200)).listen((_) {
      rows.add([DateTime.now().toIso8601String(),
                mx, my, mz, ax, ay, az, gx, gy, gz]);
    }));

=======
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:wifi_scan/wifi_scan.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:csv/csv.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ────────────────────────────────────────────────────────────
//  Hard-Iron Magnetometer Calibration
//  Range-based progress: needs 60µT spread per axis.
//  Persisted to SharedPreferences — survives app restarts.
// ────────────────────────────────────────────────────────────
class MagCalibration {
  double _minX = double.infinity,  _maxX = double.negativeInfinity;
  double _minY = double.infinity,  _maxY = double.negativeInfinity;
  double _minZ = double.infinity,  _maxZ = double.negativeInfinity;

  double offsetX = 0, offsetY = 0, offsetZ = 0;
  int sampleCount = 0;

  double get calibrationProgress {
    const targetRange = 60.0;
    final rx = (_maxX - _minX).clamp(0.0, targetRange) / targetRange;
    final ry = (_maxY - _minY).clamp(0.0, targetRange) / targetRange;
    final rz = (_maxZ - _minZ).clamp(0.0, targetRange) / targetRange;
    return (rx + ry + rz) / 3.0;
  }

  bool get isCalibrated => calibrationProgress >= 0.95;

  void addSample(double x, double y, double z) {
    if (x < _minX) _minX = x;
    if (x > _maxX) _maxX = x;
    if (y < _minY) _minY = y;
    if (y > _maxY) _maxY = y;
    if (z < _minZ) _minZ = z;
    if (z > _maxZ) _maxZ = z;
    sampleCount++;
    if (_maxX > _minX) offsetX = (_maxX + _minX) / 2;
    if (_maxY > _minY) offsetY = (_maxY + _minY) / 2;
    if (_maxZ > _minZ) offsetZ = (_maxZ + _minZ) / 2;
  }

  List<double> correct(double rawX, double rawY, double rawZ) {
    if (!isCalibrated) return [rawX, rawY, rawZ];
    return [rawX - offsetX, rawY - offsetY, rawZ - offsetZ];
  }

  void reset() {
    _minX = double.infinity;  _maxX = double.negativeInfinity;
    _minY = double.infinity;  _maxY = double.negativeInfinity;
    _minZ = double.infinity;  _maxZ = double.negativeInfinity;
    offsetX = offsetY = offsetZ = 0;
    sampleCount = 0;
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('mag_bx', offsetX);
    await prefs.setDouble('mag_by', offsetY);
    await prefs.setDouble('mag_bz', offsetZ);
    await prefs.setBool('mag_calibrated', true);
  }

  Future<bool> load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool('mag_calibrated') ?? false)) return false;
    offsetX = prefs.getDouble('mag_bx') ?? 0;
    offsetY = prefs.getDouble('mag_by') ?? 0;
    offsetZ = prefs.getDouble('mag_bz') ?? 0;
    // Restore synthetic min/max so calibrationProgress returns 1.0
    _minX = offsetX - 30; _maxX = offsetX + 30;
    _minY = offsetY - 30; _maxY = offsetY + 30;
    _minZ = offsetZ - 30; _maxZ = offsetZ + 30;
    return true;
  }
}

// ────────────────────────────────────────────────────────────
//  App entry point
// ────────────────────────────────────────────────────────────
void main() => runApp(const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: SensorLogger(),
    ));

class SensorLogger extends StatefulWidget {
  const SensorLogger({super.key});
  @override
  State<SensorLogger> createState() => _SensorLoggerState();
}

class _SensorLoggerState extends State<SensorLogger> {

  // ── Raw sensor values ──────────────────────────────────────
  double mx = 0, my = 0, mz = 0;
  double ax = 0, ay = 0, az = 0;
  double gx = 0, gy = 0, gz = 0;

  // LPF-smoothed magnetometer (α = 0.3)
  double smx = 0, smy = 0, smz = 0;
  final double alpha = 0.3;

  // Barometer — kept in code; will be 0.0 on devices without sensor
  double _pressure = 0.0;

  // Hard-iron calibration
  final MagCalibration _magCal = MagCalibration();
  bool _calibrationMode = false;

  // WiFi — passive only, BSSID key
  Map<String, int> _wifiReadings = {};
  Timer? _wifiTimer;
  String _wifiStatus = 'Waiting…';

  // 10-reading burst buffer per grid point
  final List<Map<String, dynamic>> _buffer = [];
  bool _isBuffering = false;
  final int _bufferTarget = 10;

  // ── WARMUP GATE (Fault 2 fix) ──────────────────────────────
  // Discards first 5 accel ticks (~100ms) after recording starts.
  // Prevents the Row-0 race condition where mag stream fires before
  // the gravity vector is populated, causing mag_down ≠ |mag_vertical|.
  bool _sensorsReady = false;
  int _warmupTicks = 0;
  static const int _warmupRequired = 5;

  // Recording state
  bool recording = false;
  List<List<dynamic>> rows = [];
  final List<StreamSubscription> subs = [];
  int markerCount = 0;

  @override
  void initState() {
    super.initState();
    _loadSavedCalibration();
    _startWifiPassivePoll();
  }

  Future<void> _loadSavedCalibration() async {
    final loaded = await _magCal.load();
    if (loaded && mounted) setState(() {});
  }

  // ── WiFi passive poll — NO startScan() ────────────────────
  void _startWifiPassivePoll() {
    _pollWifi(); // immediate first poll
    _wifiTimer = Timer.periodic(const Duration(seconds: 4), (_) => _pollWifi());
  }

  Future<void> _pollWifi() async {
    final canGet = await WiFiScan.instance.canGetScannedResults();
    if (canGet != CanGetScannedResults.yes) {
      if (mounted) setState(() => _wifiStatus = _wifiFailReason(canGet));
      return;
    }
    final results = await WiFiScan.instance.getScannedResults();
    final fresh = {
      for (final ap in results)
        if (ap.bssid.isNotEmpty) ap.bssid: ap.level
    };
    if (mounted) {
      setState(() {
        if (fresh.isNotEmpty) {
          _wifiReadings = fresh;
          _wifiStatus = '${fresh.length} APs';
        } else {
          // Keep last good set — don't blank out during OS throttle window
          _wifiStatus = '${_wifiReadings.length} APs (cached)';
        }
      });
    }
  }

  String _wifiFailReason(CanGetScannedResults reason) {
    switch (reason) {
      case CanGetScannedResults.noLocationPermissionRequired:
        return 'Need location permission';
      case CanGetScannedResults.noLocationServiceDisabled:
        return 'Location services OFF';
      case CanGetScannedResults.notSupported:
        return 'WiFi not supported';
      default:
        return 'Unavailable ($reason)';
    }
  }

  // ── Earth-frame magnetic features ─────────────────────────
  // Full rotation matrix — orientation independent.
  // Replaces all previous _computeAdvancedFeatures variants.
  Map<String, double> _computeEarthFrame(
    double cx, double cy, double cz,  // bias-corrected mag
    double aX, double aY, double aZ,  // raw accelerometer
  ) {
    final gNorm = sqrt(aX*aX + aY*aY + aZ*aZ);
    if (gNorm < 0.1) {
      final total = sqrt(cx*cx + cy*cy + cz*cz);
      return {
        'mag_total': total, 'mag_horizontal': total,
        'mag_vertical': 0,  'mag_north': total,
        'mag_east': 0,      'mag_down': 0,
      };
    }
    final ugx = aX/gNorm, ugy = aY/gNorm, ugz = aZ/gNorm;

    // East = gravity × mag (cross product)
    double ex = ugy*cz - ugz*cy;
    double ey = ugz*cx - ugx*cz;
    double ez = ugx*cy - ugy*cx;
    final eNorm = sqrt(ex*ex + ey*ey + ez*ez);
    if (eNorm < 0.001) {
      final total = sqrt(cx*cx + cy*cy + cz*cz);
      return {
        'mag_total': total, 'mag_horizontal': total,
        'mag_vertical': 0,  'mag_north': total,
        'mag_east': 0,      'mag_down': 0,
      };
    }
    ex /= eNorm; ey /= eNorm; ez /= eNorm;

    // North = East × gravity
    final nx = ey*ugz - ez*ugy;
    final ny = ez*ugx - ex*ugz;
    final nz = ex*ugy - ey*ugx;

    final magNorth = nx*cx + ny*cy + nz*cz;
    final magEast  = ex*cx + ey*cy + ez*cz;
    final magDown  = ugx*cx + ugy*cy + ugz*cz;
    final magTotal = sqrt(cx*cx + cy*cy + cz*cz);
    final magHoriz = sqrt(magNorth*magNorth + magEast*magEast);

    return {
      'mag_total':      magTotal,
      'mag_horizontal': magHoriz,
      'mag_vertical':   magDown.abs(),
      'mag_north':      magNorth,
      'mag_east':       magEast,
      'mag_down':       magDown,
    };
  }

  // ── Burst buffer ───────────────────────────────────────────
  void _startGridPointRecording() {
    // Guard: don't start if already buffering or sensors not warm
    if (_isBuffering || !_sensorsReady) {
      if (!_sensorsReady) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Sensors initialising — wait 1 second and try again'),
          duration: Duration(seconds: 2),
        ));
      }
      return;
    }
    _buffer.clear();
    setState(() => _isBuffering = true);
  }

  void _collectBufferSample(Map<String, dynamic> point) {
    if (!_isBuffering || _buffer.length >= _bufferTarget) return;
    _buffer.add(point);
    setState(() {});

    if (_buffer.length >= _bufferTarget) {
      _isBuffering = false;
      final avg = _averageBuffer(_buffer);
      rows.add(_toRow(avg));
      markerCount++;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Point $markerCount saved (avg of $_bufferTarget readings)'),
        backgroundColor: const Color(0xFF00C896),
        duration: const Duration(seconds: 1),
      ));
    }
  }

  Map<String, dynamic> _averageBuffer(List<Map<String, dynamic>> buf) {
    final avg = <String, dynamic>{};
    for (final key in buf[0].keys) {
      final val = buf[0][key];
      if (val is num) {
        avg[key] = buf
            .map((r) => (r[key] as num).toDouble())
            .reduce((a, b) => a + b) / buf.length;
      } else {
        avg[key] = val;
      }
    }
    avg['marker']    = markerCount;
    avg['timestamp'] = DateTime.now().toIso8601String();
    return avg;
  }

  List<dynamic> _toRow(Map<String, dynamic> d) => [
    d['timestamp'],   d['marker'],
    d['raw_mx'],      d['raw_my'],      d['raw_mz'],
    d['mag_total'],   d['mag_horizontal'], d['mag_vertical'],
    d['mag_north'],   d['mag_east'],    d['mag_down'],
    d['acc_x'],       d['acc_y'],       d['acc_z'],
    d['gyro_x'],      d['gyro_y'],      d['gyro_z'],
    d['pressure_hpa'],
    d['wifi_json'],
  ];

  Map<String, dynamic> _buildSnapshot() {
    final corrected = _magCal.correct(smx, smy, smz);
    final features  = _computeEarthFrame(
      corrected[0], corrected[1], corrected[2], ax, ay, az,
    );
    return {
      'raw_mx': smx,        'raw_my': smy,        'raw_mz': smz,
      'mag_total':          features['mag_total'],
      'mag_horizontal':     features['mag_horizontal'],
      'mag_vertical':       features['mag_vertical'],
      'mag_north':          features['mag_north'],
      'mag_east':           features['mag_east'],
      'mag_down':           features['mag_down'],
      'acc_x': ax,          'acc_y': ay,          'acc_z': az,
      'gyro_x': gx,         'gyro_y': gy,         'gyro_z': gz,
      'pressure_hpa':       _pressure,
      'wifi_json':          _buildRelativeWifi(),
    };
  }

  String _buildRelativeWifi() {
    if (_wifiReadings.isEmpty) return '{}';
    final maxRssi = _wifiReadings.values.reduce((a, b) => a > b ? a : b);
    final relative = {
      for (final e in _wifiReadings.entries) e.key: e.value - maxRssi
    };
    final sorted = relative.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Map.fromEntries(sorted.take(6)).toString();
  }

  // ── Start / Stop Recording ─────────────────────────────────
  void startRecording() async {
    final locStatus = await Permission.location.request();
    if (!locStatus.isGranted) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Location permission required'),
        backgroundColor: Colors.red,
      ));
      return;
    }

    if (!_magCal.isCalibrated && mounted) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Magnetometer not calibrated'),
          content: const Text(
            'Hard-iron calibration improves accuracy significantly. '
            'Calibrate now (recommended) or proceed without?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Calibrate First'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Proceed Anyway'),
            ),
          ],
        ),
      );
      if (proceed == false) { _startCalibration(); return; }
    }

    // Reset warmup gate for this session
    _sensorsReady = false;
    _warmupTicks  = 0;

    markerCount = 0;
    rows = [[
      'timestamp', 'marker',
      'raw_mx', 'raw_my', 'raw_mz',
      'mag_total', 'mag_horizontal', 'mag_vertical',
      'mag_north', 'mag_east', 'mag_down',
      'acc_x', 'acc_y', 'acc_z',
      'gyro_x', 'gyro_y', 'gyro_z',
      'pressure_hpa',
      'wifi_json',
    ]];

    subs.add(magnetometerEventStream().listen((e) {
      smx = alpha * e.x + (1 - alpha) * smx;
      smy = alpha * e.y + (1 - alpha) * smy;
      smz = alpha * e.z + (1 - alpha) * smz;
      mx = e.x; my = e.y; mz = e.z;

      if (_calibrationMode) {
        _magCal.addSample(e.x, e.y, e.z);
      }
    }));

    subs.add(accelerometerEventStream().listen((e) {
      ax = e.x; ay = e.y; az = e.z;

      // ── WARMUP GATE ──────────────────────────────────────
      // Skip first _warmupRequired ticks so all streams are
      // populated before any snapshot is built (fixes Row-0 race).
      if (!_sensorsReady) {
        _warmupTicks++;
        if (_warmupTicks >= _warmupRequired) {
          _sensorsReady = true;
        }
        return; // don't feed buffer during warmup
      }

      if (_isBuffering) _collectBufferSample(_buildSnapshot());
    }));

    subs.add(gyroscopeEventStream().listen((e) {
      gx = e.x; gy = e.y; gz = e.z;
    }));

    // Barometer — EventChannel works for sensors_plus v4.x.
    // On devices with no barometer (like this one), pressure stays 0.0.
    // Keep the code so it activates automatically if deployed on
    // a device that has a barometer sensor.
    try {
      const baroChannel = EventChannel(
        'dev.fluttercommunity.plus/sensors/barometer',
      );
      subs.add(baroChannel.receiveBroadcastStream().listen(
        (dynamic data) {
          if (mounted && data is List && data.isNotEmpty) {
            setState(() => _pressure = (data[0] as num).toDouble());
          }
        },
        onError: (e) => debugPrint('Barometer error: $e'),
      ));
    } catch (e) {
      debugPrint('Barometer unavailable: $e');
    }

>>>>>>> main
    setState(() => recording = true);
  }

  Future<void> stopRecording() async {
<<<<<<< HEAD
    for (var s in subs) s.cancel();
    subs.clear();

    try {
      final dirPath = await _getExportPath();
      final filePath = '$dirPath/sensor_log_${DateTime.now().millisecondsSinceEpoch}.csv';
      
      final csv = const ListToCsvConverter().convert(rows);
      await File(filePath).writeAsString(csv);
      
      setState(() => recording = false);
      
      print("FILE SAVED TO: $filePath");

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved to Documents/sensor_logs'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 5),
          )
        );
      }
    } catch (e) {
      print("Error saving: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red)
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Sensor Logger')), 
      body: Center(
        child: ElevatedButton(
          onPressed: recording ? stopRecording : startRecording,
          child: Text(recording ? 'STOP & SAVE' : 'START RECORDING'),
          style: ElevatedButton.styleFrom(
            backgroundColor: recording ? Colors.red : Colors.green,
            padding: EdgeInsets.all(24)
          ),
=======
    for (final s in subs) s.cancel();
    subs.clear();
    _isBuffering  = false;
    _sensorsReady = false;

    try {
      final dir = Directory('/sdcard/Documents/sensor_logs');
      if (!await dir.exists()) await dir.create(recursive: true);
      final path = '${dir.path}/log_${DateTime.now().millisecondsSinceEpoch}.csv';
      await File(path).writeAsString(const ListToCsvConverter().convert(rows));
      setState(() => recording = false);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Saved $markerCount points → $path'),
        backgroundColor: Colors.green,
        duration: const Duration(seconds: 4),
      ));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Save error: $e'),
        backgroundColor: Colors.red,
      ));
    }
  }

  // ── Calibration ────────────────────────────────────────────
  void _startCalibration() {
    _magCal.reset();
    setState(() => _calibrationMode = true);

    BuildContext? dlgCtx;
    StreamSubscription? calSub;

    calSub = magnetometerEventStream().listen((e) {
      if (!_calibrationMode) return;
      _magCal.addSample(e.x, e.y, e.z);
      if (_magCal.isCalibrated) {
        _magCal.save();
        _calibrationMode = false;
        if (mounted) setState(() {});
        if (dlgCtx != null && dlgCtx!.mounted) {
          Navigator.of(dlgCtx!).pop();
        }
        calSub?.cancel();
        _showCalibrationComplete();
      }
    });

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        dlgCtx = ctx;
        return AlertDialog(
          title: const Text('Calibrating Magnetometer'),
          content: StreamBuilder(
            stream: Stream.periodic(const Duration(milliseconds: 200)),
            builder: (_, __) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Rotate phone slowly in a figure-8 pattern until 100%.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 16),
                LinearProgressIndicator(value: _magCal.calibrationProgress),
                const SizedBox(height: 8),
                Text(
                  '${(_magCal.calibrationProgress * 100).toInt()}%  '
                  '(${_magCal.sampleCount} samples)',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                _calibrationMode = false;
                calSub?.cancel();
                Navigator.of(ctx).pop();
              },
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    ).then((_) {
      calSub?.cancel();
      if (mounted) setState(() => _calibrationMode = false);
    });
  }

  void _showCalibrationComplete() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        'Calibrated! Bias — '
        'X: ${_magCal.offsetX.toStringAsFixed(1)}  '
        'Y: ${_magCal.offsetY.toStringAsFixed(1)}  '
        'Z: ${_magCal.offsetZ.toStringAsFixed(1)} µT',
      ),
      backgroundColor: Colors.green,
      duration: const Duration(seconds: 5),
    ));
  }

  @override
  void dispose() {
    _wifiTimer?.cancel();
    for (final s in subs) s.cancel();
    super.dispose();
  }

  // ── UI ─────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Indoor Nav Logger v8'),
        backgroundColor: Colors.indigo[900],
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: Icon(
              Icons.tune,
              color: _magCal.isCalibrated ? Colors.greenAccent : Colors.orange,
            ),
            tooltip: _magCal.isCalibrated ? 'Recalibrate' : 'Calibrate (required)',
            onPressed: _calibrationMode ? null : _startCalibration,
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [

            _StatusRow(
              label: 'Calibration',
              value: _magCal.isCalibrated ? 'OK ✓' : 'Not done ✗',
              ok: _magCal.isCalibrated,
            ),
            const SizedBox(height: 8),
            _StatusRow(
              label: 'WiFi APs',
              value: _wifiStatus,
              ok: _wifiReadings.isNotEmpty,
            ),
            const SizedBox(height: 8),
            _StatusRow(
              label: 'Pressure',
              value: _pressure > 0
                  ? '${_pressure.toStringAsFixed(2)} hPa'
                  : 'No barometer',
              ok: _pressure > 0,
            ),
            const SizedBox(height: 8),
            _StatusRow(
              label: 'Points saved',
              value: '$markerCount',
              ok: markerCount > 0,
            ),
            if (recording) ...[
              const SizedBox(height: 8),
              _StatusRow(
                label: 'Sensors',
                value: _sensorsReady ? 'Ready ✓' : 'Warming up…',
                ok: _sensorsReady,
              ),
            ],

            const SizedBox(height: 32),

            ElevatedButton.icon(
              onPressed: recording ? stopRecording : startRecording,
              icon: Icon(recording ? Icons.stop : Icons.fiber_manual_record),
              label: Text(recording ? 'STOP & SAVE' : 'START RECORDING'),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(240, 60),
                backgroundColor: recording ? Colors.red[700] : Colors.indigo,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),

            const SizedBox(height: 24),

            if (recording) ...[
              if (_isBuffering) ...[
                Text(
                  'Recording ${_buffer.length}/$_bufferTarget — hold still',
                  style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: _buffer.length / _bufferTarget,
                ),
              ] else
                OutlinedButton.icon(
                  // Dim button while sensors warming up
                  onPressed: _sensorsReady ? _startGridPointRecording : null,
                  icon: const Icon(Icons.add_location_alt),
                  label: Text(
                    _sensorsReady
                        ? 'ADD GRID POINT  (hold still)'
                        : 'Warming up…',
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(240, 52),
                  ),
                ),
            ],

          ],
>>>>>>> main
        ),
      ),
    );
  }
<<<<<<< HEAD
=======
}

class _StatusRow extends StatelessWidget {
  final String label, value;
  final bool ok;
  const _StatusRow({
    required this.label, required this.value, required this.ok,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Colors.grey, fontSize: 14)),
        Text(
          value,
          style: TextStyle(
            color: ok ? Colors.green : Colors.orange,
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
      ],
    );
  }
>>>>>>> main
}