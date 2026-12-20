import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shake/shake.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'audio_handler.dart';
import 'audio_bridge.dart';
import 'connection_error_view.dart';

// Nullable — will be set after async init. All audio channel handlers check
// for null before casting so a failed init never crashes the app.
AudioHandler? audioHandler;
Future<void>? _audioInitialization;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Force portrait orientation
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  // Make the status bar transparent so the web app bleeds edge-to-edge
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.black,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  // Initialize Firebase dynamically in Flutter
  try {
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: "AIzaSyDQRQpKcx8-kdyTwOc1B-81nRLVFAeNO8o",
        appId: "1:496268619758:web:beb3105f7d88af4ba2a8ff",
        messagingSenderId: "496268619758",
        projectId: "beatx-music-palyer",
        storageBucket: "beatx-music-palyer.firebasestorage.app",
      ),
    );
    debugPrint('Firebase dynamically initialized in Flutter wrapper');
  } catch (e) {
    debugPrint('Firebase init failed in Flutter wrapper: $e');
  }

  // Launch the app immediately — never block on audio init
  runApp(const BeatxApp());

  // Initialize audio service in the background after the UI is up
  _audioInitialization = _initAudioInBackground();
}

/// Initializes the audio service after the app is already running.
/// Uses a [NoOpAudioHandler] fallback so failures are silent.
Future<void> _initAudioInBackground() async {
  try {
    audioHandler = await initAudioService();
    debugPrint('AudioService initialized successfully');
  } catch (e) {
    debugPrint('AudioService init failed, using NoOp fallback: $e');
    try {
      audioHandler = await AudioService.init(
        builder: () => NoOpAudioHandler(),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.beatx.app.channel.audio',
          androidNotificationChannelName: 'Music Playback',
        ),
      );
    } catch (e2) {
      debugPrint('NoOp fallback also failed: $e2');
      // audioHandler stays null — web audio fallback kicks in
    }
  }
}

class BeatxApp extends StatelessWidget {
  const BeatxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Beatx',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2ECC71)),
      ),
      home: const BeatxWebView(),
    );
  }
}

class BeatxWebView extends StatefulWidget {
  const BeatxWebView({super.key});

  @override
  State<BeatxWebView> createState() => _BeatxWebViewState();
}

class _BeatxWebViewState extends State<BeatxWebView>
    with WidgetsBindingObserver {
  bool _foreground = true;

  @override
  void didChangeMetrics() {
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    _controller
        .runJavaScript('document.body.style.paddingBottom = "${keyboard}px";')
        .catchError((Object error) {
          debugPrint('Keyboard inset bridge: $error');
        });
  }

  Future<void> _installMobileSearch() async {
    final script = await rootBundle.loadString('assets/mobile_search.js');
    if (mounted) await _controller.runJavaScript(script);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      final handler = audioHandler;
      if (handler is MyAudioHandler) {
        _controller
            .runJavaScript(
              'if (window.onFlutterAudioStateChange) { window.onFlutterAudioStateChange(${handler.player.playing}, ${handler.player.position.inMilliseconds}, ${handler.player.duration?.inMilliseconds ?? 0}); }',
            )
            .catchError((Object error) {
              debugPrint('Audio resume bridge: $error');
            });
      }
    }
  }

  late final WebViewController _controller;
  bool _isLoading = true;
  bool _hasLoadError = false;
  StreamSubscription<dynamic>? _playingSub,
      _positionSub,
      _durationSub,
      _processingSub;
  StreamSubscription<dynamic>? _notificationSub;
  String _deviceFingerprint = 'unknown_flutter';
  ShakeDetector? _shakeDetector;
  final DateTime _appStartTime = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _setupWebView();
    _initDeviceFingerprint();
    _listenForPushNotifications();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _playingSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _processingSub?.cancel();
    _notificationSub?.cancel();
    final handler = audioHandler;
    if (handler is MyAudioHandler) {
      handler.onNextCallback = null;
      handler.onPrevCallback = null;
      handler.onLikeCallback = null;
    }
    _shakeDetector?.stopListening();
    super.dispose();
  }

  Future<void> _initDeviceFingerprint() async {
    final deviceInfo = DeviceInfoPlugin();
    String fp = 'unknown_flutter';
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        AndroidDeviceInfo androidInfo = await deviceInfo.androidInfo;
        fp =
            'Android_${androidInfo.brand}_${androidInfo.model}_${androidInfo.id}';
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        IosDeviceInfo iosInfo = await deviceInfo.iosInfo;
        fp = 'iOS_${iosInfo.name}_${iosInfo.identifierForVendor ?? 'unknown'}';
      }
    } catch (e) {
      debugPrint('Error getting device info: $e');
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _deviceFingerprint = fp;
    });
    _injectFingerprint();
    _setupShakeDetector();
  }

  void _injectFingerprint() {
    try {
      _controller.runJavaScript(
        "if (window.setDeviceFingerprint) { window.setDeviceFingerprint(${jsonEncode(_deviceFingerprint)}); }",
      );
    } catch (_) {}
  }

  void _setupShakeDetector() {
    _shakeDetector = ShakeDetector.autoStart(
      onPhoneShake: (_) async {
        if (!mounted) {
          return;
        }
        try {
          await _controller.runJavaScript(
            'if (window.onFlutterShakeReport) { window.onFlutterShakeReport(${jsonEncode(_deviceFingerprint)}); }',
          );
        } catch (e) {
          debugPrint('Shake report bridge error: $e');
        }
      },
      shakeThresholdGravity: 3.5,
      shakeSlopTimeMS: 250,
      shakeCountResetTime: 1200,
      minimumShakeCount: 2,
    );
  }

  void _listenForPushNotifications() {
    try {
      _notificationSub = FirebaseFirestore.instance
          .collection('push_notifications')
          .orderBy('sentAt', descending: true)
          .limit(1)
          .snapshots()
          .listen(
            (snapshot) {
              if (snapshot.docs.isNotEmpty) {
                final doc = snapshot.docs.first;
                final data = doc.data();
                final Timestamp? sentAt = data['sentAt'] as Timestamp?;
                if (sentAt != null) {
                  final sentDateTime = sentAt.toDate();
                  if (sentDateTime.isAfter(_appStartTime)) {
                    if (mounted) {
                      _showLocalNotification(
                        context,
                        data['title'] ?? 'Notification',
                        data['body'] ?? '',
                      );
                    }
                  }
                }
              }
            },
            onError: (Object error) =>
                debugPrint('Firestore notification listener error: $error'),
          );
      debugPrint('Firestore push notifications listener started');
    } catch (e) {
      debugPrint('Error listening to push notifications: $e');
    }
  }

  void _showLocalNotification(BuildContext context, String title, String body) {
    final overlay = Overlay.of(context);
    late OverlayEntry entry;

    entry = OverlayEntry(
      builder: (context) => Positioned(
        top: MediaQuery.of(context).padding.top + 12,
        left: 16,
        right: 16,
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B), // slate-800
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFF334155),
                width: 1.5,
              ), // slate-700
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.4),
                  blurRadius: 16,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(
                      0xFF2ECC71,
                    ).withOpacity(0.2), // primary tint
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.notifications_active,
                    color: Color(0xFF2ECC71),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        body,
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.7),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.close,
                    color: Colors.white60,
                    size: 20,
                  ),
                  onPressed: () {
                    entry.remove();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );

    overlay.insert(entry);

    // Auto dismiss after 5 seconds
    Future.delayed(const Duration(seconds: 5), () {
      if (entry.mounted) {
        entry.remove();
      }
    });
  }

  void _setupWebView() {
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0F172A))
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Mobile Safari/537.36 BeatxMobileApp',
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) {
              setState(() {
                _isLoading = true;
                _hasLoadError = false;
              });
            }
          },
          onPageFinished: (_) {
            if (!mounted || _hasLoadError) return;
            setState(() => _isLoading = false);
            // Inject CSS to hide any browser-ish artefacts and make it feel native
            _controller.runJavaScript('''
              document.body.style.overscrollBehavior = 'none auto';
              document.body.style.userSelect = 'none';
              document.body.style.webkitUserSelect = 'none';
              document.addEventListener('contextmenu', function(e) {
                e.preventDefault();
              });
              document.querySelectorAll('img, a').forEach(function(el) {
                el.setAttribute('draggable', 'false');
              });
            ''');

            // Inject device fingerprint when page completes loading
            _injectFingerprint();
            _installMobileSearch().catchError((Object error) {
              debugPrint('Mobile search bridge: $error');
            });

            // Set up audio handler callbacks once WebView is ready
            _setupAudioCallbacks();
          },
          onWebResourceError: (error) {
            if (mounted && error.isForMainFrame == true) {
              setState(() {
                _hasLoadError = true;
                _isLoading = false;
              });
            }
            debugPrint('WebView error: \${error.description}');
          },
          onNavigationRequest: (request) {
            return NavigationDecision.navigate;
          },
        ),
      )
      ..addJavaScriptChannel(
        'FlutterAuthChannel',
        onMessageReceived: (JavaScriptMessage message) {
          try {
            final data = jsonDecode(message.message);
            if (data['action'] == 'open_chrome') {
              final url = Uri.parse(data['url']);
              launchUrl(url, mode: LaunchMode.externalApplication);
            }
          } catch (e) {
            debugPrint('Error parsing auth channel message: $e');
          }
        },
      )
      ..addJavaScriptChannel(
        'FlutterAudioChannel',
        onMessageReceived: (JavaScriptMessage message) {
          _handleAudioMessage(message.message);
        },
      )
      ..loadRequest(Uri.parse('https://ma-pata-mi-nota.netlify.app/'));
  }

  /// Sets up the next/prev/like callbacks from the audio handler to the WebView.
  /// Called again each time the page finishes loading.
  Future<void> _setupAudioCallbacks() async {
    final initialization = _audioInitialization;
    if (initialization != null) {
      await initialization;
    }
    if (!mounted) {
      return;
    }

    final handler = audioHandler;
    if (handler == null || handler is! MyAudioHandler) return;

    handler.onNextCallback = () async {
      try {
        await _controller.runJavaScript(
          "if (window.onNotificationPrevNext) { window.onNotificationPrevNext('next'); }",
        );
      } catch (e) {
        // ignore: empty_catches
      }
    };
    handler.onPrevCallback = () async {
      try {
        await _controller.runJavaScript(
          "if (window.onNotificationPrevNext) { window.onNotificationPrevNext('prev'); }",
        );
      } catch (e) {
        // ignore: empty_catches
      }
    };
    handler.onLikeCallback = () async {
      try {
        await _controller.runJavaScript(
          "if (window.onNotificationLike) { window.onNotificationLike(); }",
        );
      } catch (e) {
        // ignore: empty_catches
      }
    };

    // Listen to play/pause, position, duration, and completion events
    if (_playingSub != null) return;
    _playingSub = handler.player.playingStream.listen((playing) async {
      try {
        await _controller.runJavaScript(
          "if (window.onFlutterAudioStateChange) { window.onFlutterAudioStateChange($playing, ${handler.player.position.inMilliseconds}, ${handler.player.duration?.inMilliseconds ?? 0}); }",
        );
      } catch (e) {
        // ignore: empty_catches
      }
    });

    _positionSub = handler.player.positionStream.listen((position) async {
      if (!_foreground) return;
      try {
        await _controller.runJavaScript(
          "if (window.onFlutterAudioPositionChange) { window.onFlutterAudioPositionChange(${position.inMilliseconds}); }",
        );
      } catch (e) {
        // ignore: empty_catches
      }
    });

    _durationSub = handler.player.durationStream.listen((duration) async {
      try {
        if (duration != null) {
          await _controller.runJavaScript(
            "if (window.onFlutterAudioDurationChange) { window.onFlutterAudioDurationChange(${duration.inMilliseconds}); }",
          );
        }
      } catch (e) {
        // ignore: empty_catches
      }
    });

    _processingSub = handler.player.processingStateStream.listen((state) async {
      try {
        if (state == ProcessingState.completed) {
          final pos = handler.player.position;
          final dur = handler.player.duration;
          if (dur != null && pos >= dur - const Duration(seconds: 1)) {
            await _controller.runJavaScript(
              "if (window.onNotificationPrevNext) { window.onNotificationPrevNext('next'); }",
            );
          }
        }
      } catch (e) {
        // ignore: empty_catches
      }
    });
  }

  Future<void> _handleAudioMessage(String rawMessage) async {
    try {
      final initialization = _audioInitialization;
      if (initialization != null) {
        await initialization;
      }
      if (!mounted) {
        return;
      }

      final handler = audioHandler;
      if (handler == null || handler is! MyAudioHandler) return;

      await dispatchAudioMessage(rawMessage, handler);
    } catch (e) {
      debugPrint('Error handling audio channel message: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (await _controller.canGoBack()) {
          await _controller.goBack();
        }
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: const Color(0xFF0F172A),
        extendBodyBehindAppBar: true,
        body: Stack(
          children: [
            // The WebView fills the entire screen including under status bar
            WebViewWidget(controller: _controller),
            if (_hasLoadError)
              ConnectionErrorView(
                onRetry: () async {
                  setState(() {
                    _hasLoadError = false;
                    _isLoading = true;
                  });
                  try {
                    await _controller.reload();
                  } catch (_) {
                    if (mounted) {
                      setState(() {
                        _hasLoadError = true;
                        _isLoading = false;
                      });
                    }
                  }
                },
              ),
            // Native-feeling splash/loading screen
            if (_isLoading)
              Container(
                color: const Color(0xFF0F172A),
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 80,
                        height: 80,
                        decoration: BoxDecoration(
                          color: const Color(0xFF2ECC71),
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: const Icon(
                          Icons.music_note,
                          color: Colors.white,
                          size: 48,
                        ),
                      ),
                      const SizedBox(height: 24),
                      const Text(
                        'Beatx',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -1,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Your music, everywhere.',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.5),
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 48),
                      SizedBox(
                        width: 28,
                        height: 28,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: const Color(0xFF2ECC71).withOpacity(0.8),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
