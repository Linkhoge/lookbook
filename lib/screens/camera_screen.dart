import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  static const _gold = Color(0xFFCCA251);

  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  int _cameraIndex = 0;
  FlashMode _flashMode = FlashMode.off;
  bool _starting = false;
  bool _takingPicture = false;
  String? _error;
  int _cameraGeneration = 0;
  bool _restartAfterStart = false;
  String _locationLabel = 'getting gps';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_startCameraAndLocation());
  }

  Future<void> _startCameraAndLocation() async {
    await _startCamera();
    if (mounted) await _loadLocation();
  }

  Future<void> _startCamera() async {
    if (!mounted) return;
    if (_starting) {
      _restartAfterStart = true;
      return;
    }
    _starting = true;
    if (mounted) setState(() => _error = null);
    final generation = ++_cameraGeneration;
    CameraController? candidate;

    try {
      if (_cameras.isEmpty) {
        _cameras = await availableCameras();
        final backCamera = _cameras.indexWhere(
          (camera) => camera.lensDirection == CameraLensDirection.back,
        );
        if (backCamera >= 0) _cameraIndex = backCamera;
      }
      if (_cameras.isEmpty) {
        throw CameraException('no-camera', 'No camera was found.');
      }

      if (_cameraIndex >= _cameras.length) _cameraIndex = 0;
      final controller = CameraController(
        _cameras[_cameraIndex],
        ResolutionPreset.high,
        enableAudio: false,
      );
      candidate = controller;

      await controller.initialize();
      if (!kIsWeb) await controller.setFlashMode(_flashMode);
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (generation != _cameraGeneration ||
          (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
        await controller.dispose();
        return;
      }
      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _controller = controller;
        _error = null;
      });
      candidate = null;
    } on CameraException catch (error) {
      if (candidate != null) unawaited(candidate.dispose());
      if (mounted) {
        setState(() {
          _error = kIsWeb
              ? 'allow webcam access in your browser and check that no other app is using it'
              : switch (error.code) {
                  'CameraAccessDenied' =>
                    'allow camera access in settings to use lookbook',
                  'CameraAccessDeniedWithoutPrompt' =>
                    'allow camera access in settings to use lookbook',
                  _ => 'the camera could not be opened. try again',
                };
        });
      }
    } catch (_) {
      if (candidate != null) unawaited(candidate.dispose());
      if (mounted) {
        setState(() {
          _error = kIsWeb
              ? 'allow webcam access in your browser and check that no other app is using it'
              : 'the camera could not be opened. try again';
        });
      }
    } finally {
      _starting = false;
      final restart = _restartAfterStart && _controller == null && mounted;
      _restartAfterStart = false;
      if (restart) {
        unawaited(_startCamera());
      }
    }
  }

  Future<void> _loadLocation() async {
    if (mounted) setState(() => _locationLabel = 'getting gps');

    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) setState(() => _locationLabel = 'gps off');
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 8),
        ),
      );
      if (!mounted) return;

      setState(() {
        _locationLabel =
            '${position.latitude.toStringAsFixed(3)} · '
            '${position.longitude.toStringAsFixed(3)}';
      });
    } catch (_) {
      if (mounted) setState(() => _locationLabel = 'gps unavailable');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _cameraGeneration++;
      if (mounted) setState(() => _controller = null);
      if (controller != null) unawaited(controller.dispose());
    } else if (state == AppLifecycleState.resumed && _controller == null) {
      if (_starting) {
        _restartAfterStart = true;
      } else {
        unawaited(_startCamera());
      }
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2 || _starting) return;
    final oldController = _controller;
    final nextIndex = (_cameraIndex + 1) % _cameras.length;
    setState(() {
      _controller = null;
      _cameraIndex = nextIndex;
      if (_cameras[nextIndex].lensDirection != CameraLensDirection.back) {
        _flashMode = FlashMode.off;
      }
    });
    await oldController?.dispose();
    if (mounted) await _startCamera();
  }

  Future<void> _toggleFlash() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    final nextMode = _flashMode == FlashMode.off
        ? FlashMode.torch
        : FlashMode.off;
    try {
      await controller.setFlashMode(nextMode);
      if (mounted) setState(() => _flashMode = nextMode);
    } catch (_) {
      if (mounted) _message('Flash is unavailable on this camera.');
    }
  }

  Future<void> _takePicture() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        controller.value.isTakingPicture ||
        _takingPicture) {
      return;
    }

    setState(() => _takingPicture = true);
    try {
      final photo = await controller.takePicture();
      if (!mounted) return;

      final usePhoto = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => _PhotoReviewScreen(photo: photo)),
      );
      if (usePhoto == true && mounted) {
        Navigator.of(context).pop(photo);
      }
    } on CameraException {
      if (mounted) _message('Could not take the photo. Try again.');
    } finally {
      if (mounted) setState(() => _takingPicture = false);
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Widget _control({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: onPressed,
          color: Colors.white,
          iconSize: 24,
          icon: Icon(icon),
        ),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            letterSpacing: 0.6,
          ),
        ),
      ],
    );
  }

  Widget _locationChip() {
    return Semantics(
      label: 'camera location: $_locationLabel',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.my_location_rounded,
              color: Colors.white,
              size: 14,
            ),
            const SizedBox(width: 7),
            Text(
              _locationLabel,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.2,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _preview(CameraController controller) {
    final previewSize = controller.value.previewSize;
    if (previewSize == null) return CameraPreview(controller);

    return LayoutBuilder(
      builder: (context, constraints) {
        final screenRatio = constraints.maxWidth / constraints.maxHeight;
        final previewRatio = previewSize.height / previewSize.width;
        final scale = previewRatio < screenRatio
            ? screenRatio / previewRatio
            : previewRatio / screenRatio;

        return ClipRect(
          child: Transform.scale(
            scale: scale,
            child: Center(child: CameraPreview(controller)),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final controller = _controller;
    if (controller != null) unawaited(controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (controller != null && controller.value.isInitialized)
            _preview(controller)
          else
            Center(
              child: _error == null
                  ? const CircularProgressIndicator(color: Colors.white)
                  : Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.no_photography_outlined,
                            color: Colors.white,
                            size: 36,
                          ),
                          const SizedBox(height: 14),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: _starting ? null : _startCamera,
                            child: _starting
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text('try again'),
                          ),
                        ],
                      ),
                    ),
            ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        color: Colors.white,
                        icon: const Icon(Icons.close),
                      ),
                      const Expanded(
                        child: Text(
                          'LOOKBOOK',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 2,
                          ),
                        ),
                      ),
                      _control(
                        icon: _flashMode == FlashMode.off
                            ? Icons.flash_off_outlined
                            : Icons.flash_on_outlined,
                        label: 'FLASH',
                        onPressed: _toggleFlash,
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(32, 0, 32, 28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _locationChip(),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          const SizedBox(width: 56),
                          GestureDetector(
                            onTap: _takePicture,
                            child: AnimatedOpacity(
                              duration: const Duration(milliseconds: 100),
                              opacity: _takingPicture ? 0.6 : 1,
                              child: Container(
                                width: 76,
                                height: 76,
                                padding: const EdgeInsets.all(5),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(color: _gold, width: 3),
                                ),
                                child: Container(
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          _control(
                            icon: Icons.flip_camera_android_outlined,
                            label: 'FLIP',
                            onPressed: _switchCamera,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoReviewScreen extends StatelessWidget {
  const _PhotoReviewScreen({required this.photo});

  final XFile photo;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: FutureBuilder(
                  future: photo.readAsBytes(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const Text(
                        'could not open this photo',
                        style: TextStyle(color: Colors.white),
                      );
                    }
                    if (!snapshot.hasData) {
                      return const CircularProgressIndicator(
                        color: Colors.white,
                      );
                    }
                    return Image.memory(snapshot.data!, fit: BoxFit.contain);
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white54),
                      ),
                      child: const Text('Retake'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFCCA251),
                        foregroundColor: Colors.black,
                      ),
                      child: const Text('Use photo'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
