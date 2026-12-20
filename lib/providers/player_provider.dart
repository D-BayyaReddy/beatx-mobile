import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'dart:math';
import '../services/api_service.dart';

class PlayerProvider extends ChangeNotifier {
  final AudioPlayer _audioPlayer = AudioPlayer();

  List<dynamic> _queue = [];
  int _currentIndex = -1;
  bool _isPlaying = false;
  bool _isShuffle = false;

  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;

  final List<String> _likedSongIds = [];

  PlayerProvider() {
    _initAudioPlayer();
  }

  dynamic get currentSong => _currentIndex >= 0 && _currentIndex < _queue.length
      ? _queue[_currentIndex]
      : null;
  bool get isPlaying => _isPlaying;
  Duration get duration => _duration;
  Duration get position => _position;
  bool get isShuffle => _isShuffle;
  List<dynamic> get queue => _queue;

  void _initAudioPlayer() {
    _audioPlayer.playerStateStream.listen((playerState) {
      final isPlaying = playerState.playing;
      final processingState = playerState.processingState;
      if (processingState == ProcessingState.completed) {
        playNext();
      }
      _isPlaying = isPlaying;
      notifyListeners();
    });

    _audioPlayer.durationStream.listen((duration) {
      _duration = duration ?? Duration.zero;
      notifyListeners();
    });

    _audioPlayer.positionStream.listen((position) {
      _position = position;
      notifyListeners();
    });
  }

  bool isSongLiked(String id) {
    return _likedSongIds.contains(id);
  }

  void toggleLikeSong(dynamic song) {
    final id = song['id'];
    if (id == null) return;

    if (_likedSongIds.contains(id)) {
      _likedSongIds.remove(id);
    } else {
      _likedSongIds.add(id);
    }
    notifyListeners();
  }

  Future<void> playSong(dynamic song, {List<dynamic>? newQueue}) async {
    if (song == null) return;

    if (newQueue != null) {
      _queue = List.from(newQueue);
    } else if (!_queue.any((s) => s['id'] == song['id'])) {
      _queue.add(song);
    }

    _currentIndex = _queue.indexWhere((s) => s['id'] == song['id']);

    // Extract streaming URL
    String? url = ApiService.getBestDownloadUrl(song['downloadUrl']);

    if (url != null) {
      try {
        await _audioPlayer.setUrl(url);
        _audioPlayer.play();
        _isPlaying = true;
        notifyListeners();
      } catch (e) {
        debugPrint("Error playing audio: $e");
      }
    } else {
      debugPrint("No streaming URL found for song: ${song['name']}");
    }
  }

  void togglePlay() {
    if (currentSong == null) return;

    if (_audioPlayer.playing) {
      _audioPlayer.pause();
    } else {
      _audioPlayer.play();
    }
  }

  void playNext() {
    if (_queue.isEmpty) return;

    if (_isShuffle) {
      final random = Random();
      _currentIndex = random.nextInt(_queue.length);
    } else {
      if (_currentIndex < _queue.length - 1) {
        _currentIndex++;
      } else {
        _currentIndex = 0; // Loop back to start
      }
    }
    playSong(_queue[_currentIndex]);
  }

  void playPrev() {
    if (_queue.isEmpty) return;

    if (_position.inSeconds > 3) {
      seek(Duration.zero);
      return;
    }

    if (_currentIndex > 0) {
      _currentIndex--;
    } else {
      _currentIndex = _queue.length - 1;
    }
    playSong(_queue[_currentIndex]);
  }

  void seek(Duration position) {
    _audioPlayer.seek(position);
  }

  void toggleShuffle() {
    _isShuffle = !_isShuffle;
    notifyListeners();
  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    super.dispose();
  }
}
