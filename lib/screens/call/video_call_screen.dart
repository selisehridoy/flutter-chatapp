import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../models/call_session.dart';
import '../../models/chat_user.dart';
import '../../services/call_service.dart';
import '../../services/chat_service.dart';

class VideoCallScreen extends StatefulWidget {
  final String callId;
  final String peerUserId;
  final bool isCaller;

  const VideoCallScreen({
    super.key,
    required this.callId,
    required this.peerUserId,
    required this.isCaller,
  });

  @override
  State<VideoCallScreen> createState() => _VideoCallScreenState();
}

class _VideoCallScreenState extends State<VideoCallScreen> {
  final CallService _callService = CallService();
  final ChatService _chatService = ChatService();
  final Set<String> _remoteCandidateKeys = <String>{};
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  StreamSubscription<List<RTCIceCandidate>>? _candidatesSub;
  StreamSubscription<CallSession?>? _callSub;

  bool _micEnabled = true;
  bool _cameraEnabled = true;
  bool _speakerOn = true;
  bool _remoteDescriptionSet = false;
  bool _localDescriptionSet = false;
  bool _ending = false;
  String _statusText = 'Connecting...';

  @override
  void initState() {
    super.initState();
    _setup();
  }

  @override
  void dispose() {
    _disposeResources();
    super.dispose();
  }

  Future<void> _setup() async {
    try {
      await _localRenderer.initialize();
      await _remoteRenderer.initialize();
      await _createPeerConnection();
      _listenCallState();
      _listenRemoteCandidates();

      if (widget.isCaller) {
        await _createAndSendOffer();
        if (mounted) {
          setState(() => _statusText = 'Ringing...');
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusText = 'Call setup failed');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to start call: $e')),
      );
    }
  }

  Future<void> _createPeerConnection() async {
    final config = <String, dynamic>{
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'},
        {'urls': 'stun:stun1.l.google.com:19302'},
      ],
      'sdpSemantics': 'unified-plan',
    };

    final pc = await createPeerConnection(config);
    final media = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': {
        'facingMode': 'user',
      },
    });

    for (final track in media.getTracks()) {
      await pc.addTrack(track, media);
    }

    _localRenderer.srcObject = media;

    pc.onTrack = (RTCTrackEvent event) {
      if (event.track.kind == 'video' && event.streams.isNotEmpty) {
        _remoteRenderer.srcObject = event.streams.first;
        if (mounted) {
          setState(() => _statusText = 'In call');
        }
      }
    };

    pc.onIceCandidate = (candidate) {
      if (candidate.candidate == null) return;
      _callService.addIceCandidate(
        widget.callId,
        isCaller: widget.isCaller,
        candidate: candidate,
      );
    };

    pc.onConnectionState = (state) {
      if (!mounted) return;
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          setState(() => _statusText = 'In call');
          break;
        case RTCPeerConnectionState.RTCPeerConnectionStateConnecting:
          setState(() => _statusText = 'Connecting...');
          break;
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          setState(() => _statusText = 'Reconnecting...');
          break;
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          setState(() => _statusText = 'Connection failed');
          break;
        default:
          break;
      }
    };

    _peerConnection = pc;
    _localStream = media;
  }

  void _listenRemoteCandidates() {
    _candidatesSub = _callService
        .streamRemoteCandidates(widget.callId, isCaller: widget.isCaller)
        .listen((candidates) async {
      final pc = _peerConnection;
      if (pc == null) return;
      for (final c in candidates) {
        final key = '${c.sdpMid}|${c.sdpMLineIndex}|${c.candidate}';
        if (_remoteCandidateKeys.contains(key)) continue;
        _remoteCandidateKeys.add(key);
        try {
          await pc.addCandidate(c);
        } catch (_) {}
      }
    });
  }

  void _listenCallState() {
    _callSub = _callService.streamCall(widget.callId).listen((call) async {
      if (!mounted || call == null) return;

      final status = call.status;
      if (status == 'rejected') {
        setState(() => _statusText = 'Call declined');
        await Future<void>.delayed(const Duration(milliseconds: 450));
        if (mounted) Navigator.of(context).maybePop();
        return;
      }
      if (status == 'ended') {
        setState(() => _statusText = 'Call ended');
        await Future<void>.delayed(const Duration(milliseconds: 350));
        if (mounted) Navigator.of(context).maybePop();
        return;
      }

      final pc = _peerConnection;
      if (pc == null) return;

      if (widget.isCaller) {
        final answer = call.answer;
        if (!_remoteDescriptionSet &&
            answer != null &&
            (answer['sdp'] as String?)?.isNotEmpty == true) {
          await pc.setRemoteDescription(
            RTCSessionDescription(
              answer['sdp'] as String?,
              answer['type'] as String?,
            ),
          );
          _remoteDescriptionSet = true;
        }
      } else {
        final offer = call.offer;
        if (!_remoteDescriptionSet &&
            offer != null &&
            (offer['sdp'] as String?)?.isNotEmpty == true) {
          await pc.setRemoteDescription(
            RTCSessionDescription(
              offer['sdp'] as String?,
              offer['type'] as String?,
            ),
          );
          _remoteDescriptionSet = true;
        }
        if (_remoteDescriptionSet && !_localDescriptionSet) {
          final answer = await pc.createAnswer({
            'offerToReceiveAudio': 1,
            'offerToReceiveVideo': 1,
          });
          await pc.setLocalDescription(answer);
          await _callService.saveAnswer(widget.callId, answer);
          _localDescriptionSet = true;
        }
      }
    });
  }

  Future<void> _createAndSendOffer() async {
    final pc = _peerConnection;
    if (pc == null) return;
    final offer = await pc.createOffer({
      'offerToReceiveAudio': 1,
      'offerToReceiveVideo': 1,
    });
    await pc.setLocalDescription(offer);
    await _callService.saveOffer(widget.callId, offer);
    _localDescriptionSet = true;
  }

  Future<void> _toggleMic() async {
    final stream = _localStream;
    if (stream == null) return;
    final next = !_micEnabled;
    for (final track in stream.getAudioTracks()) {
      track.enabled = next;
    }
    if (mounted) setState(() => _micEnabled = next);
  }

  Future<void> _toggleCamera() async {
    final stream = _localStream;
    if (stream == null) return;
    final next = !_cameraEnabled;
    for (final track in stream.getVideoTracks()) {
      track.enabled = next;
    }
    if (mounted) setState(() => _cameraEnabled = next);
  }

  Future<void> _switchCamera() async {
    final stream = _localStream;
    if (stream == null) return;
    final tracks = stream.getVideoTracks();
    if (tracks.isNotEmpty) {
      await Helper.switchCamera(tracks.first);
    }
  }

  Future<void> _toggleSpeaker() async {
    final next = !_speakerOn;
    await Helper.setSpeakerphoneOn(next);
    if (mounted) setState(() => _speakerOn = next);
  }

  Future<void> _endCall() async {
    if (_ending) return;
    _ending = true;
    try {
      await _callService.endCall(widget.callId);
    } catch (_) {
      // Keep UI responsive even if signaling write fails.
    } finally {
      if (mounted) Navigator.of(context).maybePop();
    }
  }

  Future<void> _disposeResources() async {
    await _candidatesSub?.cancel();
    await _callSub?.cancel();
    final stream = _localStream;
    if (stream != null) {
      for (final track in stream.getTracks()) {
        await track.stop();
      }
      await stream.dispose();
    }
    _localRenderer.srcObject = null;
    _remoteRenderer.srcObject = null;
    await _localRenderer.dispose();
    await _remoteRenderer.dispose();
    await _peerConnection?.close();
    await _peerConnection?.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Video call'),
      ),
      body: SafeArea(
        child: StreamBuilder<ChatUser?>(
          stream: _chatService.streamUserById(widget.peerUserId),
          builder: (context, snap) {
            final peerName = snap.data?.name ?? 'Unknown';

            return Stack(
              children: [
                Positioned.fill(
                  child: _remoteRenderer.srcObject != null
                      ? RTCVideoView(
                          _remoteRenderer,
                          objectFit:
                              RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                        )
                      : Container(
                          color: const Color(0xFF151515),
                          alignment: Alignment.center,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircleAvatar(
                                radius: 36,
                                child: Text(
                                  peerName.isNotEmpty
                                      ? peerName[0].toUpperCase()
                                      : 'U',
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                peerName,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _statusText,
                                style: const TextStyle(color: Colors.white70),
                              ),
                            ],
                          ),
                        ),
                ),
                Positioned(
                  right: 14,
                  top: 14,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 120,
                      height: 170,
                      child: _localRenderer.srcObject != null
                          ? RTCVideoView(
                              _localRenderer,
                              mirror: true,
                              objectFit: RTCVideoViewObjectFit
                                  .RTCVideoViewObjectFitCover,
                            )
                          : Container(color: Colors.black26),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 26,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      FilledButton.tonal(
                        onPressed: _toggleMic,
                        child: Icon(_micEnabled ? Icons.mic : Icons.mic_off),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.tonal(
                        onPressed: _toggleCamera,
                        child: Icon(
                          _cameraEnabled
                              ? Icons.videocam_rounded
                              : Icons.videocam_off_rounded,
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.tonal(
                        onPressed: _switchCamera,
                        child: const Icon(Icons.cameraswitch_rounded),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.tonal(
                        onPressed: _toggleSpeaker,
                        child: Icon(
                          _speakerOn
                              ? Icons.volume_up_rounded
                              : Icons.hearing_disabled_rounded,
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: theme.colorScheme.error,
                          foregroundColor: theme.colorScheme.onError,
                        ),
                        onPressed: _endCall,
                        child: const Icon(Icons.call_end),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
