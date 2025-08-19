import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_sound/flutter_sound.dart';
import 'package:excel/excel.dart' as excel;
import 'package:path_provider/path_provider.dart';

void main() async {
  // Ensure Flutter engine is initialized before plugins
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const HeartbeatApp());
}

class HeartbeatApp extends StatelessWidget {
  const HeartbeatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Heartbeat Recorder',
      theme: ThemeData(
        primarySwatch: Colors.red,
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.red,
          brightness: Brightness.dark,
        ),
      ),
      home: const RecorderScreen(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class RecorderScreen extends StatefulWidget {
  const RecorderScreen({super.key});

  @override
  _RecorderScreenState createState() => _RecorderScreenState();
}

class _RecorderScreenState extends State<RecorderScreen> {
  FlutterSoundRecorder? _recorder;
  StreamSubscription? _recorderSubscription;

  bool _isRecorderReady = false;
  bool _isRecording = false;
  double _decibelLevel = 0.0;

  Timer? _logTimer;
  late excel.Excel _excel;
  late excel.Sheet _sheet;

  @override
  void dispose() {
    _stopRecording();
    _recorder?.closeRecorder();
    _recorder = null;
    _recorderSubscription?.cancel();
    super.dispose();
  }

  /// Request mic + storage/media permissions
  Future<bool> _requestPermissionsAndInit() async {
    final micStatus = await Permission.microphone.request();
    PermissionStatus? storageStatus;
    PermissionStatus? manageExtStatus;
    int sdkInt = 0;
    if (Platform.isAndroid) {
      try {
        sdkInt = int.parse((await File('/system/build.prop').readAsLines()).firstWhere((line) => line.startsWith('ro.build.version.sdk')).split('=')[1].trim());
      } catch (e) {
        sdkInt = 33; // Assume Android 13+ if unknown
      }
      if (sdkInt >= 33) {
        // Android 13+ (API 33+): request media permissions
        final audioStatus = await Permission.audio.request();
        final photosStatus = await Permission.photos.request();
        final videosStatus = await Permission.videos.request();
        storageStatus = (audioStatus.isGranted || photosStatus.isGranted || videosStatus.isGranted)
            ? PermissionStatus.granted
            : PermissionStatus.denied;
      } else if (sdkInt >= 30) {
        // Android 11/12: request MANAGE_EXTERNAL_STORAGE
        manageExtStatus = await Permission.manageExternalStorage.request();
        storageStatus = manageExtStatus;
      } else {
        // Android 10 and below: request legacy storage
        storageStatus = await Permission.storage.request();
      }
    } else {
      // iOS or other platforms
      storageStatus = await Permission.storage.request();
    }

    final allGranted = micStatus.isGranted && storageStatus.isGranted;

    if (allGranted) {
      _recorder ??= FlutterSoundRecorder();
      await _recorder!.openRecorder();
      await _recorder!.setSubscriptionDuration(const Duration(milliseconds: 100));
      setState(() => _isRecorderReady = true);
      return true;
    }
    if (!mounted) return false;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Microphone and Storage/Media access required.')),
    );
    // Optionally, guide user to settings for MANAGE_EXTERNAL_STORAGE
    if (manageExtStatus != null && manageExtStatus.isDenied) {
      openAppSettings();
    }
    return false;
  }

  Future<void> _startRecording() async {
    _excel = excel.Excel.createExcel();
    _sheet = _excel['DecibelData'];
    _sheet.appendRow(["Timestamp", "Decibel (dB)"]);

    await _recorder!.startRecorder(toFile: 'temp_record.aac', codec: Codec.aacADTS);

    _recorderSubscription = _recorder!.onProgress!.listen((e) {
      if (e.decibels != null) {
        setState(() {
          _decibelLevel = e.decibels!;
        });
      }
    });

    _logTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      final timestamp = DateTime.now().toIso8601String();
      _sheet.appendRow([timestamp, _decibelLevel]);
    });

    setState(() {
      _isRecording = true;
    });
  }

  Future<void> _stopRecording() async {
    await _recorder!.stopRecorder();
    await _recorderSubscription?.cancel();
    _recorderSubscription = null;
    _logTimer?.cancel();

    String? filePath;
    if (Platform.isAndroid) {
      // Save directly to public Downloads folder
      filePath = "/storage/emulated/0/Download/decibel_data.xlsx";
    } else {
      // Fallback for other platforms
      final List<Directory>? dirs =
          await getExternalStorageDirectories(type: StorageDirectory.downloads);
      if (dirs == null || dirs.isEmpty) {
        debugPrint("❌ Could not find Downloads directory");
        return;
      }
      filePath = "${dirs.first.path}/decibel_data.xlsx";
    }

    final file = File(filePath);
    await file.create(recursive: true);
    await file.writeAsBytes(_excel.encode()!);

    debugPrint("✅ Excel file saved at: $filePath");

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Data saved to Downloads:\n$filePath")),
      );
    }

    setState(() {
      _isRecording = false;
      _decibelLevel = 0.0;
    });
  }

  Future<void> _toggleRecording() async {
    if (_isRecording) {
      _stopRecording();
    } else {
      bool granted = await _requestPermissionsAndInit();
      if (granted) {
        _startRecording();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Heartbeat Decibel Meter'),
        centerTitle: true,
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const Text(
              'Live Decibel Level',
              style: TextStyle(fontSize: 24, color: Colors.white70),
            ),
            const SizedBox(height: 20),
            Container(
              width: 220,
              height: 220,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: _isRecording ? Colors.redAccent : Colors.grey,
                  width: 8,
                ),
                boxShadow: [
                  if (_isRecording)
                    BoxShadow(
                      color: Colors.redAccent.withOpacity(0.5),
                      blurRadius: 20,
                      spreadRadius: 5,
                    ),
                ],
              ),
              child: Center(
                child: Text(
                  '${_decibelLevel.toStringAsFixed(1)} dB',
                  style: const TextStyle(
                    fontSize: 42,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 40),
            Text(
              _getStatusText(),
              style: const TextStyle(fontSize: 18, color: Colors.white54),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: FloatingActionButton.large(
        onPressed: _toggleRecording,
        backgroundColor: Colors.red,
        child: Icon(
          _isRecording ? Icons.stop_rounded : Icons.mic_rounded,
          size: 40,
        ),
      ),
    );
  }

  String _getStatusText() {
    if (_isRecording) {
      return 'Recording...';
    }
    return 'Press the button to start recording';
  }
}
