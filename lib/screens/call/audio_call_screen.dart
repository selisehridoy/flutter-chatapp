import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../models/call_session.dart';
import '../../models/chat_user.dart';
import '../../services/call_service.dart';
import '../../services/chat_service.dart';

class AudioCallScreen extends StatefulWidget {
  final String callId;
  final String peerUserId;
  final bool isCaller;

  const AudioCallScreen({
    super.key,
    required this.callId,
    required this.peerUserId,
    required this.isCaller,
  });

  @override
  State<AudioCallScreen> createState() => _AudioCallScreenState();
}

class _AudioCallScreenState extends State<AudioCallScreen> {
  final CallService _callService = CallService();
  final ChatService _chatService = ChatService();
  final Set<String> _remoteCandidateKeys = <String>{};

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  StreamSubscription<List<RTCIceCandidate>>? _candidatesSub;
  StreamSubscription<CallSession?>? _callSub;

  bool _micEnabled = true;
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
      await _createPeerConnection();
      _listenCallState();
      _listenRemoteCandidates();

      if (widget.isCaller) {
        await _createAndSendOffer();
        if (mounted) {
          setState(() => _statusText = 'Ringing...');
        }
      } else {
        if (mounted) {
          setState(() => _statusText = 'Connecting...');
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
      'video': false,
    });

    for (final track in media.getTracks()) {
      await pc.addTrack(track, media);
    }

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
        case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
          setState(() => _statusText = 'Call ended');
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
        } catch (_) {
          // Ignore malformed/late candidates.
        }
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
      if (status == 'accepted' && mounted) {
        setState(() => _statusText = 'Connecting...');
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
          final answer = await pc.createAnswer();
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
      'offerToReceiveVideo': 0,
    });
    await pc.setLocalDescription(offer);
    await _callService.saveOffer(widget.callId, offer);
    _localDescriptionSet = true;
  }

  Future<void> _toggleMic() async {
    final stream = _localStream;
    if (stream == null) return;
    final enabled = !_micEnabled;
    for (final track in stream.getAudioTracks()) {
      track.enabled = enabled;
    }
    if (mounted) setState(() => _micEnabled = enabled);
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
      // If signaling fails, still close local call UI.
    } finally {
      if (mounted) {
        Navigator.of(context).maybePop();
      }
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
    await _peerConnection?.close();
    await _peerConnection?.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Audio call'),
      ),
      body: SafeArea(
        child: Center(
          child: StreamBuilder<ChatUser?>(
            stream: _chatService.streamUserById(widget.peerUserId),
            builder: (context, snap) {
              final name = snap.data?.name ?? 'Unknown';
              final initials =
                  name.isNotEmpty ? name[0].toUpperCase() : 'U';

              return Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircleAvatar(
                      radius: 44,
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: Text(
                        initials,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      name,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _statusText,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 40),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        FilledButton.tonal(
                          onPressed: _toggleMic,
                          child: Icon(
                            _micEnabled ? Icons.mic : Icons.mic_off,
                          ),
                        ),
                        const SizedBox(width: 14),
                        FilledButton.tonal(
                          onPressed: _toggleSpeaker,
                          child: Icon(
                            _speakerOn
                                ? Icons.volume_up_rounded
                                : Icons.hearing_disabled_rounded,
                          ),
                        ),
                        const SizedBox(width: 14),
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
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
