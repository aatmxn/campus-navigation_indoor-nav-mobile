import 'dart:async';
import 'dart:io';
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

    setState(() => recording = true);
  }

  Future<void> stopRecording() async {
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
        ),
      ),
    );
  }
}