// The sound add-on of the A320 trainer: two classes.
//
// BinauralStream wraps any stream for headphones. Every sound is heard through the ears of MIT's KEMAR head
// (Gardner and Martin, "HRTF Measurements of a KEMAR Dummy-Head Microphone", MIT Media Lab, 1994) from the
// direction hearing.gd gives it; when the direction changes, the old and the new filter are blended.
//
// SpeakerBed sits on the master bus. Godot sends every placed sound to the subwoofer channel at full power and full
// range (audio_stream_player_3d.cpp: "LFE - always full power"). Here that channel is cut above 120 Hz (ITU-R BS.775)
// and lowered by the 10 dB that receivers add to it. It can also swap the side and rear pairs, for outputs that number
// them the other way round, play a test noise in one speaker, and report each channel's level.
#include <gdextension_interface.h>
#include <godot_cpp/classes/audio_frame.hpp>
#include <godot_cpp/classes/audio_effect.hpp>
#include <godot_cpp/classes/audio_effect_instance.hpp>
#include <godot_cpp/classes/audio_server.hpp>
#include <godot_cpp/classes/audio_stream.hpp>
#include <godot_cpp/classes/audio_stream_playback.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <atomic>
#include <cmath>
#include <cstring>
#include <vector>
#if defined(__ARM_NEON)
#include <arm_neon.h>
#endif

using namespace godot;

struct Ears {
	int count = 0, taps = 0;
	std::vector<float> way;    // x right, y up, z back: three for each direction
	std::vector<float> taps_of; // left then right ear for each direction, reversed in time
	int nearest(const Vector3 &d) const {
		int best = 0;
		float most = -2.0f;
		for (int i = 0; i < count; i++) {
			float c = way[i * 3] * d.x + way[i * 3 + 1] * d.y + way[i * 3 + 2] * d.z;
			if (c > most) { most = c; best = i; }
		}
		return best;
	}
};
static Ears ears;

static inline float dot(const float *a, const float *b, int n) {
#if defined(__ARM_NEON)
	float32x4_t s0 = vdupq_n_f32(0), s1 = s0, s2 = s0, s3 = s0;
	for (int i = 0; i < n; i += 16) {
		s0 = vfmaq_f32(s0, vld1q_f32(a + i), vld1q_f32(b + i));
		s1 = vfmaq_f32(s1, vld1q_f32(a + i + 4), vld1q_f32(b + i + 4));
		s2 = vfmaq_f32(s2, vld1q_f32(a + i + 8), vld1q_f32(b + i + 8));
		s3 = vfmaq_f32(s3, vld1q_f32(a + i + 12), vld1q_f32(b + i + 12));
	}
	return vaddvq_f32(vaddq_f32(vaddq_f32(s0, s1), vaddq_f32(s2, s3)));
#else
	float s[16] = {};
	for (int i = 0; i < n; i += 16)
		for (int k = 0; k < 16; k++) s[k] += a[i + k] * b[i + k];
	float t = 0;
	for (int k = 0; k < 16; k++) t += s[k];
	return t;
#endif
}

class BinauralPlayback : public AudioStreamPlayback {
	GDCLASS(BinauralPlayback, AudioStreamPlayback)
	std::vector<float> past;            // what was heard last, for the filters
	int from = -1;
	std::atomic<int> to{ -1 };
	std::atomic<float> point{ 1.0f };   // 1 a point; lower: partly from all round

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("aim", "direction", "point"), &BinauralPlayback::aim);
		ClassDB::bind_method(D_METHOD("aimed"), &BinauralPlayback::aimed);
	}

public:
	Ref<AudioStreamPlayback> inner;
	void aim(const Vector3 &direction, double p) {
		if (ears.count == 0) return;
		to.store(ears.nearest(direction), std::memory_order_relaxed);
		point.store((float)p, std::memory_order_relaxed);
	}
	int64_t aimed() const { return to.load(); }
	void _start(double p) override {
		std::fill(past.begin(), past.end(), 0.0f);
		from = -1;
		if (inner.is_valid()) inner->start(p);
	}
	void _stop() override { if (inner.is_valid()) inner->stop(); }
	bool _is_playing() const override { return inner.is_valid() && inner->is_playing(); }
	int32_t _get_loop_count() const override { return inner.is_valid() ? inner->get_loop_count() : 0; }
	double _get_playback_position() const override { return inner.is_valid() ? inner->get_playback_position() : 0.0; }
	void _seek(double p) override { if (inner.is_valid()) inner->seek(p); }
	int32_t _mix(AudioFrame *out, float rate, int32_t frames) override {
		if (inner.is_null()) return 0;
		const PackedVector2Array got = inner->mix_audio(rate, frames);
		const int n = MIN((int)got.size(), frames);
		const Vector2 *in = got.ptr();
		const int target = to.load(std::memory_order_relaxed);
		if (ears.count == 0 || target < 0) {
			for (int i = 0; i < n; i++) { out[i].left = in[i].x; out[i].right = in[i].y; }
			for (int i = n; i < frames; i++) { out[i].left = out[i].right = 0; }
			return n;
		}
		const int T = ears.taps;
		if ((int)past.size() < T - 1 + frames) past.resize(T - 1 + frames, 0.0f);
		float *line = past.data();
		for (int i = 0; i < n; i++) line[T - 1 + i] = 0.5f * (in[i].x + in[i].y);
		for (int i = n; i < frames; i++) line[T - 1 + i] = 0.0f;
		const float *a = &ears.taps_of[(size_t)target * 2 * T];
		const float p = CLAMP(point.load(std::memory_order_relaxed), 0.0f, 1.0f);
		const float direct = sqrtf(p), wide = sqrtf(1.0f - p);
		const bool turn = from >= 0 && from != target;
		const float *b = turn ? &ears.taps_of[(size_t)from * 2 * T] : a;
		for (int i = 0; i < frames; i++) {
			float l = dot(line + i, a, T), r = dot(line + i, a + T, T);
			if (turn) {
				const float w = (float)(i + 1) / frames;
				l = l * w + dot(line + i, b, T) * (1.0f - w);
				r = r * w + dot(line + i, b + T, T) * (1.0f - w);
			}
			const float sl = i < n ? in[i].x : 0.0f, sr = i < n ? in[i].y : 0.0f;
			out[i].left = direct * l + wide * sl;
			out[i].right = direct * r + wide * sr;
		}
		from = target;
		memmove(line, line + frames, sizeof(float) * (T - 1));
		return n;
	}
};

class BinauralStream : public AudioStream {
	GDCLASS(BinauralStream, AudioStream)
	Ref<AudioStream> inner;

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("set_inner", "stream"), &BinauralStream::set_inner);
		ClassDB::bind_method(D_METHOD("get_inner"), &BinauralStream::get_inner);
		ClassDB::bind_static_method("BinauralStream", D_METHOD("load_ears", "bytes", "mix_rate"), &BinauralStream::load_ears);
	}

public:
	void set_inner(const Ref<AudioStream> &s) { inner = s; }
	Ref<AudioStream> get_inner() const { return inner; }
	Ref<AudioStreamPlayback> _instantiate_playback() const override {
		Ref<BinauralPlayback> p;
		p.instantiate();
		if (inner.is_valid()) p->inner = const_cast<AudioStream *>(inner.ptr())->instantiate_playback();
		return p;
	}
	double _get_length() const override { return inner.is_valid() ? inner->get_length() : 0.0; }
	bool _is_monophonic() const override { return false; }
	String _get_stream_name() const override { return "Binaural"; }

	/// The filters file made by ears.py; filters are resampled when the output does not run at their rate.
	static int64_t load_ears(const PackedByteArray &bytes, double mix_rate) {
		if (bytes.size() < 16 || memcmp(bytes.ptr(), "EARS", 4) != 0) return 0;
		uint32_t head[3];
		memcpy(head, bytes.ptr() + 4, 12);
		const int count = head[0], taps = head[1];
		const double rate = head[2];
		if (count < 1 || count > 4096 || taps < 16 || taps > 4096 ||
				(int64_t)bytes.size() < 16 + (int64_t)count * (12 + 8 * (int64_t)taps)) return 0;
		Ears made;
		made.count = count;
		const double ratio = mix_rate / rate;
		made.taps = fabs(ratio - 1.0) < 0.001 ? (taps + 15) / 16 * 16 : ((int)ceil(taps * ratio) + 15) / 16 * 16;
		made.way.resize(count * 3);
		made.taps_of.assign((size_t)count * 2 * made.taps, 0.0f);
		const uint8_t *at = bytes.ptr() + 16;
		std::vector<float> one(taps);
		for (int i = 0; i < count; i++) {
			memcpy(&made.way[i * 3], at, 12);
			at += 12;
			for (int e = 0; e < 2; e++) {
				memcpy(one.data(), at, taps * 4);
				at += taps * 4;
				float *to = &made.taps_of[((size_t)i * 2 + e) * made.taps];
				for (int k = 0; k < made.taps; k++) {
					double v = 0;
					if (fabs(ratio - 1.0) < 0.001) {
						v = k < taps ? one[k] : 0.0;
					} else {
						const double x = k / ratio, cut = MIN(1.0, ratio);
						for (int m = MAX(0, (int)x - 24); m <= MIN(taps - 1, (int)x + 24); m++) {
							const double d = (x - m), s = d * cut * M_PI;
							const double w = 0.5 + 0.5 * cos(M_PI * CLAMP(d / 25.0, -1.0, 1.0));
							v += one[m] * w * (fabs(s) < 1e-9 ? 1.0 : sin(s) / s) * cut;
						}
						v /= ratio;
					}
					to[made.taps - 1 - k] = (float)v;      // reversed: the filter is then a plain product
				}
			}
		}
		ears = made;
		return count;
	}
};

struct Biquad {
	double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0, x1 = 0, x2 = 0, y1 = 0, y2 = 0;
	void low(double f, double q, double rate) {
		const double w = 2.0 * M_PI * f / rate, al = sin(w) / (2.0 * q), c = cos(w), a0 = 1 + al;
		b0 = (1 - c) / 2 / a0; b1 = (1 - c) / a0; b2 = b0; a1 = -2 * c / a0; a2 = (1 - al) / a0;
	}
	void high(double f, double q, double rate) {
		const double w = 2.0 * M_PI * f / rate, al = sin(w) / (2.0 * q), c = cos(w), a0 = 1 + al;
		b0 = (1 + c) / 2 / a0; b1 = -(1 + c) / a0; b2 = b0; a1 = -2 * c / a0; a2 = (1 - al) / a0;
	}
	inline double go(double x) {
		const double y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
		x2 = x1; x1 = x; y2 = y1; y1 = y;
		return y;
	}
};

class SpeakerBed : public AudioEffect {
	GDCLASS(SpeakerBed, AudioEffect)

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("set_swap", "on"), &SpeakerBed::set_swap);
		ClassDB::bind_method(D_METHOD("get_swap"), &SpeakerBed::get_swap);
		ClassDB::bind_method(D_METHOD("set_test", "channel"), &SpeakerBed::set_test);
		ClassDB::bind_method(D_METHOD("set_lfe_db", "db"), &SpeakerBed::set_lfe_db);
		ClassDB::bind_method(D_METHOD("level", "channel"), &SpeakerBed::level);
	}

public:
	std::atomic<bool> swap{ false };
	std::atomic<int> test{ -1 };
	std::atomic<float> lfe{ 0.31623f };
	std::atomic<float> levels[8] = {};
	AudioFrame held[3][4096] = {};          // the side and rear pairs of the block before, for the swap
	int made = 0;
	void set_swap(bool on) { swap = on; }
	bool get_swap() const { return swap; }
	void set_test(int channel) { test = channel; }
	void set_lfe_db(double db) { lfe = (float)pow(10.0, db / 20.0); }
	double level(int c) const { return c >= 0 && c < 8 ? 20.0 * log10(MAX(levels[c].load(), 1e-6f)) : -120.0; }
	Ref<AudioEffectInstance> _instantiate() override;
};

class SpeakerBedInstance : public AudioEffectInstance {
	GDCLASS(SpeakerBedInstance, AudioEffectInstance)
	Biquad low[2], band[4];
	uint32_t seed = 22222;
	double pink[3] = {};

protected:
	static void _bind_methods() {}

public:
	Ref<SpeakerBed> bed;
	int pair = 0;
	void begin(double rate) {
		// fourth-order Butterworth at 120 Hz
		low[0].low(120.0, 0.54119610, rate);
		low[1].low(120.0, 1.30656296, rate);
		// test noise: 500 to 2000 Hz for a speaker, 30 to 80 Hz for the subwoofer
		const bool sub = pair == 1;
		band[0].high(500, 0.7071, rate);
		band[1].low(2000, 0.7071, rate);
		band[2].high(30, 0.7071, rate);
		band[3].low(80, 0.7071, rate);
		seed += sub ? 7919 : 0;
	}
	double noise() {
		seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5;
		const double w = (double)seed / 2147483648.0 - 1.0;
		pink[0] = 0.99765 * pink[0] + w * 0.0990460;
		pink[1] = 0.96300 * pink[1] + w * 0.2965164;
		pink[2] = 0.57000 * pink[2] + w * 1.0526913;
		return (pink[0] + pink[1] + pink[2] + w * 0.1848) * 0.25;
	}
	bool _process_silence() const override { return true; }
	void _process(const void *src, AudioFrame *dst, int32_t frames) override {
		const AudioFrame *in = (const AudioFrame *)src;
		const int channel = bed->test.load(std::memory_order_relaxed);
		if (frames > 4096) { memcpy(dst, in, sizeof(AudioFrame) * frames); return; }
		if (pair >= 2 && bed->swap.load(std::memory_order_relaxed)) {
			// the other pair is worked on after or before this one, so both play what came a block ago
			AudioFrame keep[4096];
			memcpy(keep, in, sizeof(AudioFrame) * frames);
			if (pair == 2) {
				memcpy(dst, bed->held[1], sizeof(AudioFrame) * frames);         // the sides (pair 3), a block ago
				memcpy(bed->held[2], bed->held[0], sizeof(AudioFrame) * frames); // the rears a block ago, for pair 3
				memcpy(bed->held[0], keep, sizeof(AudioFrame) * frames);
			} else {
				memcpy(dst, bed->held[2], sizeof(AudioFrame) * frames);
				memcpy(bed->held[1], keep, sizeof(AudioFrame) * frames);
			}
		} else if (dst != in) {
			memcpy(dst, in, sizeof(AudioFrame) * frames);
		}
		if (pair == 1) {
			const float gain = bed->lfe.load(std::memory_order_relaxed);
			for (int i = 0; i < frames; i++) dst[i].right = (float)(low[1].go(low[0].go(dst[i].right))) * gain;
		}
		if (channel >= 0) {
			for (int i = 0; i < frames; i++) {
				const double w = noise();
				float v = 0;
				if (channel / 2 == pair) v = channel == 3 ? (float)(band[3].go(band[2].go(w)) * 0.64) : (float)(band[1].go(band[0].go(w)) * 0.6);
				dst[i].left = channel == pair * 2 ? v : 0.0f;
				dst[i].right = channel == pair * 2 + 1 ? v : 0.0f;
			}
		}
		float l = 0, r = 0;
		for (int i = 0; i < frames; i++) { l += dst[i].left * dst[i].left; r += dst[i].right * dst[i].right; }
		if (pair < 4) {
			auto ease = [](std::atomic<float> &a, float v) { a.store(a.load() * 0.9f + v * 0.1f); };
			ease(bed->levels[pair * 2], sqrtf(l / frames));
			ease(bed->levels[pair * 2 + 1], sqrtf(r / frames));
		}
	}
};

/// Godot makes one of these for each pair of channels, in order (audio_server.cpp, _update_bus_effects).
Ref<AudioEffectInstance> SpeakerBed::_instantiate() {
	Ref<SpeakerBedInstance> one;
	one.instantiate();
	one->bed = Ref<SpeakerBed>(this);
	const int pairs = 1 + (int)AudioServer::get_singleton()->get_speaker_mode();
	one->pair = made++ % pairs;
	one->begin(AudioServer::get_singleton()->get_mix_rate());
	return one;
}

static void start(ModuleInitializationLevel level) {
	if (level != MODULE_INITIALIZATION_LEVEL_SCENE) return;
	GDREGISTER_CLASS(BinauralPlayback);
	GDREGISTER_CLASS(BinauralStream);
	GDREGISTER_CLASS(SpeakerBedInstance);
	GDREGISTER_CLASS(SpeakerBed);
}
static void finish(ModuleInitializationLevel) {}

extern "C" GDExtensionBool GDE_EXPORT ears_init(GDExtensionInterfaceGetProcAddress get, GDExtensionClassLibraryPtr lib, GDExtensionInitialization *out) {
	GDExtensionBinding::InitObject init(get, lib, out);
	init.register_initializer(start);
	init.register_terminator(finish);
	init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init.init();
}
