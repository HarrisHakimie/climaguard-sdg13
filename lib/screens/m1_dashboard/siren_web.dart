import 'package:web/web.dart' as web;

web.AudioContext? _ctx;
web.OscillatorNode? _osc;
web.GainNode? _gain;

void startWebSiren() {
  stopWebSiren();

  final ctx = web.AudioContext();
  final osc = ctx.createOscillator();
  final gain = ctx.createGain();
  final filter = ctx.createBiquadFilter();

  // Sawtooth + low-pass filter gives an industrial air-raid tone.
  osc.type = 'sawtooth';
  filter.type = 'lowpass';
  filter.frequency.value = 1800.0;

  final now = ctx.currentTime;

  // Rising and decaying civil-defense cycles across 10 seconds.
  const cycleDuration = 5.0;
  for (int cycle = 0; cycle < 2; cycle++) {
    final start = now + (cycle * cycleDuration);
    osc.frequency.setValueAtTime(240.0, start);
    osc.frequency.exponentialRampToValueAtTime(860.0, start + 3.2);
    osc.frequency.exponentialRampToValueAtTime(260.0, start + cycleDuration);
  }

  // Smooth fade-in and fade-out to avoid clicks.
  gain.gain.setValueAtTime(0.001, now);
  gain.gain.exponentialRampToValueAtTime(0.18, now + 0.4);
  gain.gain.setValueAtTime(0.18, now + 9.4);
  gain.gain.exponentialRampToValueAtTime(0.001, now + 10.0);

  osc.connect(filter);
  filter.connect(gain);
  gain.connect(ctx.destination);

  osc.start(now);
  osc.stop(now + 10.05);

  _ctx = ctx;
  _osc = osc;
  _gain = gain;
}

void stopWebSiren() {
  try {
    _osc?.stop();
  } catch (_) {}
  try {
    _osc?.disconnect();
    _gain?.disconnect();
    _ctx?.close();
  } catch (_) {}
  _osc = null;
  _gain = null;
  _ctx = null;
}
