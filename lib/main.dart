import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_mjpeg/flutter_mjpeg.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:audioplayers/audioplayers.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const EspCamApp());
}

class EspCamApp extends StatelessWidget {
  const EspCamApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'نظام المراقبة الذكي ESP32',
      theme: ThemeData(primarySwatch: Colors.blue, fontFamily: 'Arial'),
      home: const HomeScreen(),
    );
  }
}

// ================== إدارة قاعدة البيانات SQLite ==================
class DBHelper {
  static Database? _db;

  static Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await openDatabase(
      p.join(await getDatabasesPath(), 'esp_records.db'),
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE records (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            filePath TEXT,
            type TEXT,
            dateTime TEXT,
            sizeKb REAL
          )
        ''');
      },
    );
    return _db!;
  }

  static Future<int> insertRecord(Map<String, dynamic> data) async {
    final db = await database;
    return await db.insert('records', data);
  }

  static Future<List>> getRecords() async {
    final db = await database;
    return await db.query('records', orderBy: 'id DESC');
  }

  static Future<void> deleteRecord(int id) async {
    final db = await database;
    await db.delete('records', where: 'id = ?', whereArgs: [id]);
  }
}

// ================== الشاشة الرئيسية ==================
class HomeScreen extends StatefulWidget {
  const HomeScreen({Key? key}) : super(key: key);

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _ipController = TextEditingController();
  String _savedIp = '192.168.1.100';
  String _selectedAlertSound = 'إنذار الكاميرا';

  final Map<String, String> _soundOptions = {
    'إنذار الكاميرا': 'audio/alert.mp3',
  };

  bool _isCheckingConnection = false;
  bool? _isConnected;
  String _statusMessage = 'لم يتم التحقق من الاتصال بعد';
  final AudioPlayer _audioPlayer = AudioPlayer();

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _ipController.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final savedSound = prefs.getString('alert_sound') ?? 'إنذار الكاميرا';
    if (!mounted) return;
    setState(() {
      _savedIp = prefs.getString('esp_ip') ?? '192.168.1.100';
      _ipController.text = _savedIp;
      _selectedAlertSound = _soundOptions.containsKey(savedSound)
          ? savedSound
          : 'إنذار الكاميرا';
    });
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('esp_ip', _ipController.text.trim());
    await prefs.setString('alert_sound', _selectedAlertSound);

    if (!mounted) return;
    setState(() {
      _savedIp = _ipController.text.trim();
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم حفظ الإعدادات بنجاح')),
    );
  }

  Future<void> _testSound(String soundName) async {
    try {
      final path = _soundOptions[soundName]!;
      await _audioPlayer.stop();
      await _audioPlayer.play(AssetSource(path));
    } catch (_) {}
  }

  Future<void> _checkConnection() async {
    final ip = _ipController.text.trim();
    if (ip.isEmpty) return;

    setState(() {
      _isCheckingConnection = true;
      _statusMessage = 'جاري فحص الاتصال بالكاميرا...';
      _isConnected = null;
    });

    try {
      final url = Uri.parse('http://$ip/');
      final response = await http.get(url).timeout(const Duration(seconds: 5));

      if (!mounted) return;
      if (response.statusCode == 200) {
        setState(() {
          _isConnected = true;
          _statusMessage = 'متصل بنجاح! الكاميرا جاهزة ($ip)';
        });
      } else {
        setState(() {
          _isConnected = false;
          _statusMessage = 'استجابة غير متوقعة (رمز: ${response.statusCode})';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isConnected = false;
        _statusMessage = 'فشل الاتصال: الكاميرا نائمة (Deep Sleep) أو تأكد من الشبكة';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isCheckingConnection = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Color boxColor = Colors.grey.shade100;
    Color borderColor = Colors.grey.shade400;
    Color iconColor = Colors.grey.shade700;
    IconData statusIcon = Icons.help_outline;

    if (_isConnected == true) {
      boxColor = Colors.green.shade50;
      borderColor = Colors.green;
      iconColor = Colors.green.shade700;
      statusIcon = Icons.check_circle;
    } else if (_isConnected == false) {
      boxColor = Colors.red.shade50;
      borderColor = Colors.red;
      iconColor = Colors.red.shade700;
      statusIcon = Icons.error_outline;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات المراقبة الذكية')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            TextField(
              controller: _ipController,
              decoration: const InputDecoration(
                labelText: 'عنوان IP الخاص بكاميرا ESP32',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.wifi),
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _selectedAlertSound,
              decoration: const InputDecoration(
                labelText: 'اختر صوت التنبيه عند رصد خطر',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.music_note),
              ),
              items: _soundOptions.keys.map((String soundName) {
                return DropdownMenuItem<String>(
                  value: soundName,
                  child: Text(soundName),
                );
              }).toList(),
              onChanged: (String? newValue) {
                if (newValue != null) {
                  setState(() => _selectedAlertSound = newValue);
                  _testSound(newValue);
                }
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.save),
                    label: const Text('حفظ الإعدادات'),
                    style: ElevatedButton.styleFrom(minimumSize: const Size(0, 45)),
                    onPressed: _saveSettings,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: _isCheckingConnection
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.network_check),
                    label: const Text('فحص الاتصال'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 45)),
                    onPressed: _isCheckingConnection ? null : _checkConnection,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: boxColor,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: borderColor, width: 1.5),
              ),
              child: Row(
                children: [
                  Icon(statusIcon, color: iconColor, size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _statusMessage,
                      style: TextStyle(
                        color: iconColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 40, thickness: 2),
            ElevatedButton.icon(
              icon: const Icon(Icons.security),
              label: const Text('بدء المراقبة الذكية (MediaPipe)'),
              style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 50)),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => ImageLogScreen(ip: _savedIp)),
                );
              },
            ),
            const SizedBox(height: 15),
            ElevatedButton.icon(
              icon: const Icon(Icons.videocam),
              label: const Text('البث الحي (Live Stream)'),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 50),
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => LiveStreamScreen(ip: _savedIp)),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ================== شاشة المراقبة وتحليل السلوك (MediaPipe Pose فقط) ==================
class ImageLogScreen extends StatefulWidget {
  final String ip;
  const ImageLogScreen({Key? key, required this.ip}) : super(key: key);

  @override
  State<ImageLogScreen> createState() => _ImageLogScreenState();
}

class _ImageLogScreenState extends State<ImageLogScreen> {
  // ===== إعدادات الدفعات وتأكيد الخطر (قابلة للتعديل السريع) =====
  static const int _burstFrameCount = 3;         // عدد الصور بكل دفعة
  static const int _minDangerFrames = 2;         // تأكيد الخطر عند صورتين من أصل 3
  static const int _targetBurstWindowMs = 2000;  // المدة المستهدفة للدفعة (~ثانيتين)
  static const int _frameGapMs = 200;            // فاصل قصير بين صور الدفعة
  static const int _sleepRetryMs = 1500;         // انتظار عند نوم الكاميرا (Deep Sleep)
  static const int _alarmDurationSec = 20;       // متزامن مع مؤقت البازر بالأردوينو

  // ===== عتبات تحليل السلوك (نسب مئوية من أبعاد الصورة) =====
  static const double _handRaiseMargin = 0.08;        // ارتفاع المعصم فوق الكتف
  static const double _crouchThighRatio = 0.48;       // نسبة الفخذ للجذع عند القرفصاء
  static const double _closeShoulderRatio = 0.45;     // عرض الكتفين نسبةً لعرض الصورة
  static const double _closeEarRatio = 0.28;          // عرض الأذنين إذا الكتفين خارج الكادر
  static const int _lensCoverWindowSec = 5;           // نافذة فحص تغطية العدسة بعد رؤية شخص
  static const double _lensCoverBrightnessMax = 28.0; // متوسط سطوع داكن جداً (من 255)

  List> _records = [];
  bool _isMonitoring = true;
  bool _isProcessingBurst = false;
  bool _isManualCapturing = false;
  bool _cameraAwake = false;
  bool _hardwareAlarmActive = false;
  bool _isAlertDialogOpen = false;

  DateTime? _lastDangerAlertTime;
  DateTime? _lastPersonSeenTime;
  Timer? _alarmUiTimer;

  String _currentSoundPath = 'audio/alert.mp3';
  final Map<String, String> _soundOptions = {
    'إنذار الكاميرا': 'audio/alert.mp3',
  };

  final PoseDetector _poseDetector = PoseDetector(
    options: PoseDetectorOptions(
      mode: PoseDetectionMode.single,
      model: PoseDetectionModel.base,
    ),
  );
  final AudioPlayer _audioPlayer = AudioPlayer();

  @override
  void initState() {
    super.initState();
    _initMonitoring();
  }

  Future<void> _initMonitoring() async {
    await _loadRecordsAndSound();
    _startBurstMonitoring();
  }

  @override
  void dispose() {
    _isMonitoring = false;
    _alarmUiTimer?.cancel();
    _poseDetector.close();
    _audioPlayer.dispose();
    super.dispose();
  }

  Future<void> _loadRecordsAndSound() async {
    final prefs = await SharedPreferences.getInstance();
    final soundName = prefs.getString('alert_sound') ?? 'إنذار الكاميرا';
    _currentSoundPath = _soundOptions[soundName] ?? _soundOptions['إنذار الكاميرا']!;

    final data = await DBHelper.getRecords();
    if (!mounted) return;
    setState(() {
      _records = data;
    });
  }

  Future<void> _playAlertSound() async {
    try {
      await _audioPlayer.stop();
      await _audioPlayer.play(AssetSource(_currentSoundPath));
    } catch (_) {}
  }

  // إرسال إشارة الخطر إلى ESP32-CAM لتمريرها عبر UART للأردوينو (تشغيل/إيقاف البازر)
  Future<void> _setHardwareAlarm(bool turnOn) async {
    final state = turnOn ? 'on' : 'off';
    try {
      final url = Uri.parse('http://${widget.ip}/alarm?state=$state');
      await http.get(url).timeout(const Duration(seconds: 3));
    } catch (e) {
      debugPrint('فشل إرسال إشارة الإنذار إلى ESP32: $e');
    }

    if (!mounted) return;
    _alarmUiTimer?.cancel();

    if (turnOn) {
      setState(() => _hardwareAlarmActive = true);
      _alarmUiTimer = Timer(const Duration(seconds: _alarmDurationSec), () {
        if (mounted) {
          setState(() => _hardwareAlarmActive = false);
        }
      });
    } else {
      setState(() => _hardwareAlarmActive = false);
    }
  }

  PoseLandmark? _validLandmark(
    Pose pose,
    PoseLandmarkType type, {
    double minLikelihood = 0.5,
  }) {
    final lm = pose.landmarks[type];
    if (lm == null || lm.likelihood < minLikelihood) return null;
    return lm;
  }

  bool _isSideCrouched(
    PoseLandmark? shoulder,
    PoseLandmark? hip,
    PoseLandmark? knee,
    double minTorsoPx,
  ) {
    if (shoulder == null || hip == null || knee == null) return false;
    final torsoH = (hip.y - shoulder.y).abs();
    final thighH = (knee.y - hip.y).abs();
    return torsoH >= minTorsoPx && thighH < (torsoH * _crouchThighRatio);
  }

  // حساب متوسط سطوع الصورة بسرعة لكشف تغطية العدسة
  double _calculateAverageBrightness(ByteData rgba) {
    final bytes = rgba.buffer.asUint8List(rgba.offsetInBytes, rgba.lengthInBytes);
    if (bytes.isEmpty) return 255.0;
    int sum = 0;
    int count = 0;
    for (int i = 0; i + 2 < bytes.length; i += 64) {
      sum += (bytes[i] * 299 + bytes[i + 1] * 587 + bytes[i + 2] * 114) ~/ 1000;
      count++;
    }
    return count > 0 ? sum / count : 255.0;
  }

  // تحليل فريم واحد عبر MediaPipe Pose (+ فحص تغطية العدسة)
  List<String> _analyzeFrame(
    List<Pose> poses,
    int imgW,
    int imgH,
    double brightness,
  ) {
    final Set<String> reasons = {};

    if (poses.isEmpty) {
      if (_lastPersonSeenTime != null &&
          DateTime.now().difference(_lastPersonSeenTime!).inSeconds <= _lensCoverWindowSec &&
          brightness < _lensCoverBrightnessMax) {
        reasons.add('احتمال تغطية عدسة الكاميرا');
      }
      return reasons.toList();
    }

    _lastPersonSeenTime = DateTime.now();

    for (final pose in poses) {
      final leftWrist = _validLandmark(pose, PoseLandmarkType.leftWrist);
      final rightWrist = _validLandmark(pose, PoseLandmarkType.rightWrist);
      final leftShoulder = _validLandmark(pose, PoseLandmarkType.leftShoulder);
      final rightShoulder = _validLandmark(pose, PoseLandmarkType.rightShoulder);
      final leftHip = _validLandmark(pose, PoseLandmarkType.leftHip);
      final rightHip = _validLandmark(pose, PoseLandmarkType.rightHip);
      final leftKnee = _validLandmark(pose, PoseLandmarkType.leftKnee);
      final rightKnee = _validLandmark(pose, PoseLandmarkType.rightKnee);
      final nose = _validLandmark(pose, PoseLandmarkType.nose);
      final leftEar = _validLandmark(pose, PoseLandmarkType.leftEar);
      final rightEar = _validLandmark(pose, PoseLandmarkType.rightEar);

      // 1) رفع اليد باتجاه الكاميرا أو أعلى الباب
      final bool leftHandUp = leftWrist != null &&
          leftShoulder != null &&
          leftWrist.y < leftShoulder.y - (imgH * _handRaiseMargin);
      final bool rightHandUp = rightWrist != null &&
          rightShoulder != null &&
          rightWrist.y < rightShoulder.y - (imgH * _handRaiseMargin);
      if (leftHandUp || rightHandUp) {
        reasons.add('رفع اليد باتجاه الكاميرا أو أعلى الباب');
      }

      // 2) انحناء / قرفصاء مريب أمام قفل الباب
      final double minTorsoPx = imgH * 0.10;
      if (_isSideCrouched(leftShoulder, leftHip, leftKnee, minTorsoPx) ||
          _isSideCrouched(rightShoulder, rightHip, rightKnee, minTorsoPx)) {
        reasons.add('انحناء/قرفصاء مريب أمام قفل الباب');
      } else if (leftHip == null &&
          rightHip == null &&
          nose != null &&
          leftShoulder != null &&
          rightShoulder != null) {
        // شرط بديل لو الجزء السفلي من الجسم خارج زاوية الكاميرا
        final avgShoulderY = (leftShoulder.y + rightShoulder.y) / 2.0;
        final shoulderSpan = (leftShoulder.x - rightShoulder.x).abs();
        if (shoulderSpan >= imgW * 0.18 &&
            nose.y >= imgH * 0.55 &&
            avgShoulderY >= imgH * 0.72) {
          reasons.add('انحناء منخفض أمام قفل الباب');
        }
      }

      // 3) اقتراب شديد من الكاميرا
      if (leftShoulder != null && rightShoulder != null) {
        final shoulderSpan = (leftShoulder.x - rightShoulder.x).abs();
        if (shoulderSpan >= imgW * _closeShoulderRatio) {
          reasons.add('اقتراب شديد من الكاميرا');
        }
      } else if (leftEar != null && rightEar != null) {
        final earSpan = (leftEar.x - rightEar.x).abs();
        if (earSpan >= imgW * _closeEarRatio) {
          reasons.add('اقتراب شديد من الكاميرا');
        }
      }
    }

    return reasons.toList();
  }

  // نافذة تنبيه فورية تعرض آخر صورة خطرة وسبب الخطر
  void _showDangerDialog(String imagePath, String reason) {
    if (!mounted || _isAlertDialogOpen) return;
    _isAlertDialogOpen = true;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.red, size: 28),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'تنبيه أمني أمام الباب!',
                style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.file(
                File(imagePath),
                height: 220,
                width: double.infinity,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              reason,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(height: 6),
            Text(
              'تم إرسال إشارة الخطر إلى الأردوينو (البازر يعمل لمدة $_alarmDurationSec ثانية).',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              _setHardwareAlarm(false);
              Navigator.of(ctx).pop();
            },
            child: const Text('إيقاف البازر فوراً', style: TextStyle(color: Colors.red)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('حسناً'),
          ),
        ],
      ),
    ).then((_) {
      _isAlertDialogOpen = false;
    });
  }

  // حلقة دفعات: 3 صور كل ~ثانيتين، وتأكيد الخطر عند صورتين من أصل 3
  Future<void> _startBurstMonitoring() async {
    while (_isMonitoring && mounted) {
      if (_isManualCapturing) {
        await Future.delayed(const Duration(milliseconds: 150));
        continue;
      }

      // خلال فترة التهدئة (20 ثانية) بعد إنذار، ننتظر بهدوء دون تكرار التنبيهات والصور
      if (_lastDangerAlertTime != null &&
          DateTime.now().difference(_lastDangerAlertTime!).inSeconds < _alarmDurationSec) {
        await Future.delayed(const Duration(milliseconds: 500));
        continue;
      }

      final burstStart = DateTime.now();
      final bool cameraResponded = await _runBurstCycle();
      if (!_isMonitoring || !mounted) break;

      if (!cameraResponded) {
        await Future.delayed(const Duration(milliseconds: _sleepRetryMs));
      } else {
        final elapsedMs = DateTime.now().difference(burstStart).inMilliseconds;
        final remainingMs = _targetBurstWindowMs - elapsedMs;
        await Future.delayed(Duration(milliseconds: remainingMs > 150 ? remainingMs : 150));
      }
    }
  }

  Future<bool> _runBurstCycle() async {
    if (_isProcessingBurst) return false;
    _isProcessingBurst = true;

    int successfulFrames = 0;
    int dangerHits = 0;
    Uint8List? lastDangerBytes;
    final Set<String> collectedReasons = {};

    try {
      final tempDir = await getTemporaryDirectory();

      for (int i = 0; i < _burstFrameCount; i++) {
        if (!_isMonitoring || !mounted || _isManualCapturing) break;

        File? tempFile;
        try {
          final url = Uri.parse('http://${widget.ip}/capture');
          final response = await http.get(url).timeout(const Duration(milliseconds: 2500));

          if (response.statusCode != 200) {
            if (i == 0) {
              if (mounted && _cameraAwake) setState(() => _cameraAwake = false);
              return false;
            }
            continue;
          }

          if (mounted && !_cameraAwake) setState(() => _cameraAwake = true);
          successfulFrames++;

          final Uint8List imageBytes = response.bodyBytes;
          final ui.Image decoded = await decodeImageFromList(imageBytes);
          final int imgW = decoded.width;
          final int imgH = decoded.height;
          final ByteData? byteData =
              await decoded.toByteData(format: ui.ImageByteFormat.rawRgba);
          decoded.dispose();

          final double brightness =
              byteData != null ? _calculateAverageBrightness(byteData) : 255.0;

          // حفظ مؤقت للتحليل فقط ثم يُحذف مباشرة بعد الانتهاء
          tempFile = File(
            '${tempDir.path}/burst_${i}_${DateTime.now().millisecondsSinceEpoch}.jpg',
          );
          await tempFile.writeAsBytes(imageBytes);

          final inputImage = InputImage.fromFile(tempFile);
          final List<Pose> poses = await _poseDetector.processImage(inputImage);
          final List<String> frameReasons =
              _analyzeFrame(poses, imgW, imgH, brightness);

          if (frameReasons.isNotEmpty) {
            dangerHits++;
            lastDangerBytes = imageBytes; // الاحتفاظ بآخر صورة خطرة ضمن الدفعة
            collectedReasons.addAll(frameReasons);
          }
        } catch (_) {
          if (i == 0) {
            if (mounted && _cameraAwake) setState(() => _cameraAwake = false);
            return false;
          }
        } finally {
          if (tempFile != null && await tempFile.exists()) {
            await tempFile.delete();
          }
        }

        if (i < _burstFrameCount - 1 && _isMonitoring && mounted && !_isManualCapturing) {
          await Future.delayed(const Duration(milliseconds: _frameGapMs));
        }
      }

      // قرار الدفعة: خطر مؤكد فقط عند صورتين أو أكثر من أصل 3
      if (dangerHits >= _minDangerFrames && lastDangerBytes != null) {
        final now = DateTime.now();
        final reasonText =
            '⚠️ خطر ($dangerHits/$_burstFrameCount): ${collectedReasons.join(" + ")}';

        final savedPath = await _saveAlertImage(lastDangerBytes, reasonText, now);
        _lastDangerAlertTime = now;

        _playAlertSound();
        await _setHardwareAlarm(true); // إبلاغ ESP32 -> الأردوينو لتشغيل البازر
        _showDangerDialog(savedPath, reasonText);
      }

      return successfulFrames > 0;
    } finally {
      _isProcessingBurst = false;
    }
  }

  // حفظ صورة واحدة فقط عند تأكيد الخطر (أو الالتقاط اليدوي)
  Future<String> _saveAlertImage(
    Uint8List imageBytes,
    String recordType,
    DateTime timestamp,
  ) async {
    final appDir = await getApplicationDocumentsDirectory();
    final fileName = 'ALERT_${timestamp.millisecondsSinceEpoch}.jpg';
    final savedFile = File('${appDir.path}/$fileName');
    await savedFile.writeAsBytes(imageBytes);

    final sizeKb = savedFile.lengthSync() / 1024;
    final dateTimeStr = timestamp.toString().substring(0, 19);

    await DBHelper.insertRecord({
      'filePath': savedFile.path,
      'type': recordType,
      'dateTime': dateTimeStr,
      'sizeKb': sizeKb,
    });

    await _loadRecordsAndSound();
    return savedFile.path;
  }

  // زر الالتقاط اليدوي (للاختبار فقط)
  Future<void> _captureManualSnapshot() async {
    if (_isManualCapturing) return;
    setState(() => _isManualCapturing = true);
    File? tempFile;

    try {
      while (_isProcessingBurst) {
        await Future.delayed(const Duration(milliseconds: 50));
        if (!mounted || !_isMonitoring) return;
      }

      final url = Uri.parse('http://${widget.ip}/capture');
      final response = await http.get(url).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) throw Exception('HTTP ${response.statusCode}');

      final Uint8List imageBytes = response.bodyBytes;
      final ui.Image decoded = await decodeImageFromList(imageBytes);
      final int imgW = decoded.width;
      final int imgH = decoded.height;
      final ByteData? byteData =
          await decoded.toByteData(format: ui.ImageByteFormat.rawRgba);
      decoded.dispose();

      final double brightness =
          byteData != null ? _calculateAverageBrightness(byteData) : 255.0;

      final tempDir = await getTemporaryDirectory();
      tempFile = File('${tempDir.path}/manual_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await tempFile.writeAsBytes(imageBytes);

      final poses = await _poseDetector.processImage(InputImage.fromFile(tempFile));
      final reasons = _analyzeFrame(poses, imgW, imgH, brightness);

      final String label = reasons.isNotEmpty
          ? 'يدوي | ⚠️ اشتباه: ${reasons.join(" + ")}'
          : (poses.isNotEmpty ? 'يدوي | شخص عادي (آمن)' : 'يدوي | لا يوجد شخص');

      await _saveAlertImage(imageBytes, label, DateTime.now());

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم الحفظ: $label')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر الالتقاط: الكاميرا نائمة أو تأكد من الشبكة')),
      );
    } finally {
      if (tempFile != null && await tempFile.exists()) {
        await tempFile.delete();
      }
      if (mounted) {
        setState(() => _isManualCapturing = false);
      }
    }
  }

  Future<void> _deleteRecord(int id, String filePath) async {
    await DBHelper.deleteRecord(id);
    final file = File(filePath);
    if (await file.exists()) {
      await file.delete();
    }
    _loadRecordsAndSound();
  }

  @override
  Widget build(BuildContext context) {
    final String statusText = _hardwareAlarmActive
        ? '⚠️ تم إرسال إشارة خطر للأردوينو (البازر يعمل لمدة $_alarmDurationSec ثانية)'
        : (_cameraAwake
            ? 'الكاميرا مستيقظة — فحص $_burstFrameCount صور / ~2ث (تأكيد الخطر: $_minDangerFrames صور)'
            : 'بانتظار استيقاظ الكاميرا عند رصد حركة أمام الباب...');

    return Scaffold(
      appBar: AppBar(
        title: const Text('المراقبة الذكية (MediaPipe)'),
        actions: [
          if (_hardwareAlarmActive)
            IconButton(
              icon: const Icon(Icons.notifications_off, color: Colors.amber),
              tooltip: 'إيقاف البازر',
              onPressed: () => _setHardwareAlarm(false),
            ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _hardwareAlarmActive
                  ? Colors.red.shade50
                  : (_cameraAwake ? Colors.green.shade50 : Colors.blueGrey.shade50),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _hardwareAlarmActive
                    ? Colors.red
                    : (_cameraAwake ? Colors.green : Colors.blueGrey.shade300),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  _hardwareAlarmActive
                      ? Icons.warning_amber
                      : (_cameraAwake ? Icons.visibility : Icons.bedtime),
                  color: _hardwareAlarmActive
                      ? Colors.red
                      : (_cameraAwake ? Colors.green : Colors.blueGrey),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    statusText,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: _hardwareAlarmActive
                          ? Colors.red.shade800
                          : (_cameraAwake ? Colors.green.shade800 : Colors.blueGrey.shade800),
                    ),
                  ),
                ),
                if (_hardwareAlarmActive)
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                    onPressed: () => _setHardwareAlarm(false),
                    child: const Text('إيقاف', style: TextStyle(color: Colors.white)),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _records.isEmpty
                ? const Center(child: Text('لا توجد تنبيهات خطر مسجلة حالياً'))
                : ListView.builder(
                    itemCount: _records.length,
                    itemBuilder: (context, index) {
                      final record = _records[index];
                      final isDanger = record['type'].toString().contains('⚠️');
                      return Card(
                        color: isDanger ? Colors.red.shade50 : null,
                        margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        child: ListTile(
                          leading: Image.file(
                            File(record['filePath'].toString()),
                            width: 60,
                            height: 60,
                            fit: BoxFit.cover,
                            errorBuilder: (ctx, err, stack) => const Icon(Icons.broken_image),
                          ),
                          title: Text(record['dateTime'].toString()),
                          subtitle: Text(
                            '${record['type']}\nالحجم: ${(record['sizeKb'] as num).toStringAsFixed(2)} KB',
                          ),
                          isThreeLine: true,
                          trailing: IconButton(
                            icon: const Icon(Icons.delete, color: Colors.red),
                            onPressed: () => _deleteRecord(
                              record['id'] as int,
                              record['filePath'].toString(),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _isManualCapturing ? null : _captureManualSnapshot,
        tooltip: 'التقاط يدوي للاختبار',
        child: _isManualCapturing
            ? const CircularProgressIndicator(color: Colors.white)
            : const Icon(Icons.camera_alt),
      ),
    );
  }
}

// ================== شاشة البث الحي (Live Stream) ==================
class LiveStreamScreen extends StatelessWidget {
  final String ip;
  const LiveStreamScreen({Key? key, required this.ip}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final streamUrl = 'http://$ip:81/stream';

    return Scaffold(
      appBar: AppBar(
        title: const Text('مراقبة مباشرة'),
        backgroundColor: Colors.redAccent,
      ),
      body: Center(
        child: Mjpeg(
          isLive: true,
          error: (context, error, stack) {
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline, color: Colors.red, size: 50),
                const SizedBox(height: 10),
                Text('فشل الاتصال: $error', style: const TextStyle(color: Colors.red)),
              ],
            );
          },
          stream: streamUrl,
        ),
      ),
    );
  }
}