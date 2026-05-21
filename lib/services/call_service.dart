import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/call_session.dart';

class CallService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>> get _calls =>
      _firestore.collection('calls');

  String _requireUid() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) {
      throw FirebaseAuthException(
        code: 'not-authenticated',
        message: 'Please log in again.',
      );
    }
    return uid;
  }

  Future<CallSession> startAudioCall({
    required String calleeId,
    required String roomId,
  }) {
    return _startCall(
      calleeId: calleeId,
      roomId: roomId,
      type: 'audio',
    );
  }

  Future<CallSession> startVideoCall({
    required String calleeId,
    required String roomId,
  }) {
    return _startCall(
      calleeId: calleeId,
      roomId: roomId,
      type: 'video',
    );
  }

  Future<CallSession> _startCall({
    required String calleeId,
    required String roomId,
    required String type,
  }) async {
    final callerId = _requireUid();
    final callRef = _calls.doc();
    await callRef.set({
      'id': callRef.id,
      'callerId': callerId,
      'calleeId': calleeId,
      'roomId': roomId,
      'type': type,
      'status': 'ringing',
      'offer': null,
      'answer': null,
      'endedBy': null,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    final snap = await callRef.get();
    return CallSession.fromMap(snap.data() ?? {}, snap.id);
  }

  Stream<CallSession?> streamCall(String callId) {
    return _calls.doc(callId).snapshots().map((doc) {
      if (!doc.exists || doc.data() == null) return null;
      return CallSession.fromMap(doc.data()!, doc.id);
    });
  }

  Stream<List<CallSession>> incomingRingingCalls() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return Stream.value(const []);
    return _calls
        .where('calleeId', isEqualTo: uid)
        .snapshots()
        .map((snap) => snap.docs
            .map((doc) => CallSession.fromMap(doc.data(), doc.id))
            .where((call) => call.status == 'ringing')
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));
  }

  Stream<List<CallSession>> streamMyCalls() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return Stream.value(const []);
    return _calls.snapshots().map((snap) {
      final calls = snap.docs
          .map((doc) => CallSession.fromMap(doc.data(), doc.id))
          .where((call) => call.callerId == uid || call.calleeId == uid)
          .toList();
      calls.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return calls;
    });
  }

  Future<void> acceptCall(String callId) async {
    _requireUid();
    await _calls.doc(callId).set({
      'status': 'accepted',
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> rejectCall(String callId) async {
    final uid = _requireUid();
    await _calls.doc(callId).set({
      'status': 'rejected',
      'endedBy': uid,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> endCall(String callId) async {
    final uid = _requireUid();
    await _calls.doc(callId).set({
      'status': 'ended',
      'endedBy': uid,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> saveOffer(String callId, RTCSessionDescription offer) async {
    _requireUid();
    await _calls.doc(callId).set({
      'offer': {
        'type': offer.type,
        'sdp': offer.sdp,
      },
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> saveAnswer(String callId, RTCSessionDescription answer) async {
    _requireUid();
    await _calls.doc(callId).set({
      'answer': {
        'type': answer.type,
        'sdp': answer.sdp,
      },
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> addIceCandidate(
    String callId, {
    required bool isCaller,
    required RTCIceCandidate candidate,
  }) async {
    _requireUid();
    final target = isCaller ? 'callerCandidates' : 'calleeCandidates';
    await _calls.doc(callId).collection(target).add({
      'candidate': candidate.candidate,
      'sdpMid': candidate.sdpMid,
      'sdpMLineIndex': candidate.sdpMLineIndex,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Stream<List<RTCIceCandidate>> streamRemoteCandidates(
    String callId, {
    required bool isCaller,
  }) {
    final source = isCaller ? 'calleeCandidates' : 'callerCandidates';
    return _calls
        .doc(callId)
        .collection(source)
        .snapshots()
        .map((snap) => snap.docs.map((doc) {
              final data = doc.data();
              return RTCIceCandidate(
                data['candidate'] as String?,
                data['sdpMid'] as String?,
                data['sdpMLineIndex'] as int?,
              );
            }).toList());
  }
}
