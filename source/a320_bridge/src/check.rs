//! Instructor's sound and light check. A trainer aid, not an aircraft function: the real flight warning
//! computer tests itself silently. It plays every cockpit alert in turn through the same variables the
//! warning computer uses, lights MASTER WARN and MASTER CAUT with their sounds, and ends with the
//! annunciator light test. `TRAINER_CHECK_RUN` starts and stops it; `TRAINER_CHECK_STEP` names the
//! part being played (see `scripts/instructor.gd`).

use crate::Store;

/// What one moment of the check does: the part shown to the user, its length, the variables held at the
/// given value, and a sound asked for once.
struct Moment {
    step: u8,
    seconds: f64,
    hold: &'static [(&'static str, f64)],
    play: Option<&'static str>,
}

const fn hold(step: u8, seconds: f64, hold: &'static [(&'static str, f64)]) -> Moment {
    Moment { step, seconds, hold, play: None }
}

const fn play(step: u8, seconds: f64, sound: &'static str) -> Moment {
    Moment { step, seconds, hold: &[], play: Some(sound) }
}

const SCRIPT: &[Moment] = &[
    hold(1, 3.0, &[("FWC_CRC", 1.0), ("MASTER_WARNING", 1.0)]),
    hold(1, 0.8, &[]),
    hold(2, 0.6, &[("FWC_SC", 1.0), ("MASTER_CAUTION", 1.0)]),
    hold(2, 1.8, &[("MASTER_CAUTION", 1.0)]),
    hold(3, 1.5, &[("FWC_CAVALRY_CHARGE", 1.0)]),
    hold(3, 0.8, &[]),
    play(4, 1.8, "3click"),
    hold(5, 2.0, &[("FWC_CCHORD", 1.0)]),
    hold(5, 0.8, &[]),
    hold(6, 2.8, &[("AUDIO_STALL_WARNING", 1.0)]),
    hold(6, 0.8, &[]),
    hold(7, 1.6, &[("FWS_AUDIO_2500", 1.0)]),
    hold(7, 1.4, &[("FWS_AUDIO_1000", 1.0)]),
    hold(7, 1.1, &[("FWS_AUDIO_500", 1.0)]),
    hold(7, 1.2, &[("FWS_AUDIO_100_ABOVE", 1.0)]),
    hold(7, 1.2, &[("FWS_AUDIO_MINIMUMS", 1.0)]),
    hold(7, 0.8, &[("FWS_AUDIO_50", 1.0)]),
    hold(7, 0.7, &[("FWS_AUDIO_20", 1.0)]),
    hold(7, 1.1, &[("FWS_AUDIO_RETARD", 1.0)]),
    hold(7, 0.6, &[]),
    play(8, 1.8, "aural_sink_rate_new"),
    play(8, 1.8, "aural_dontsink_new"),
    play(8, 1.8, "aural_too_low_terrain"),
    play(8, 1.8, "aural_too_low_gear"),
    play(8, 1.8, "aural_too_low_flaps"),
    play(8, 2.2, "aural_pullup_new"),
    play(9, 1.8, "priorityleft"),
    play(9, 1.8, "priorityright"),
    play(9, 2.2, "dualinput"),
    play(10, 2.0, "cockpit_cabin_call_fwd"),
    play(10, 2.0, "BuzzL"),
    // 0 is the TEST position of the ANN LT switch
    hold(11, 4.0, &[("OVHD_INTLT_ANN", 0.0)]),
];

/// Variables the check borrows; each is put back as it was found.
const BORROWED: &[&str] = &[
    "FWC_CRC", "FWC_SC", "FWC_CAVALRY_CHARGE", "FWC_CCHORD", "AUDIO_STALL_WARNING", "FWS_AUDIO_2500",
    "FWS_AUDIO_1000", "FWS_AUDIO_500", "FWS_AUDIO_100_ABOVE", "FWS_AUDIO_MINIMUMS", "FWS_AUDIO_50",
    "FWS_AUDIO_20", "FWS_AUDIO_RETARD", "MASTER_WARNING", "MASTER_CAUTION", "OVHD_INTLT_ANN",
];

#[derive(Default)]
pub struct Check {
    /// seconds into the script, or None while idle
    at: Option<f64>,
    played: Option<usize>,
    /// per borrowed variable: the aircraft's own value and what the check last wrote
    saved: Vec<(f64, f64)>,
}

impl Check {
    pub fn update(&mut self, store: &mut Store, dt: f64, lines: &mut Vec<String>) {
        let wanted = store.value("TRAINER_CHECK_RUN") > 0.5;
        if !wanted {
            if self.at.is_some() {
                self.finish(store);
            }
            return;
        }
        let at = match self.at {
            Some(at) => at + dt,
            None => {
                self.saved = BORROWED.iter().map(|n| (store.value(n), store.value(n))).collect();
                self.played = None;
                0.0
            }
        };
        self.at = Some(at);
        let mut start = 0.0;
        let Some((index, moment)) = SCRIPT.iter().enumerate().find(|(_, m)| {
            start += m.seconds;
            at < start
        }) else {
            store.set("TRAINER_CHECK_RUN", 0.0);
            self.finish(store);
            return;
        };
        for (i, name) in BORROWED.iter().enumerate() {
            let now = store.value(name);
            let (own, written) = &mut self.saved[i];
            // a change nobody here made is the aircraft's, and is what gets restored
            if (now - *written).abs() > 1e-9 {
                *own = now;
            }
            let target = moment.hold.iter().find(|(n, _)| n == name).map(|(_, v)| *v);
            // aurals are silenced while another part plays; lights and switches stay the aircraft's own
            let quiet = name.starts_with("FWC_") || name.starts_with("FWS_") || name.starts_with("AUDIO_");
            let value = target.unwrap_or(if quiet { 0.0 } else { *own });
            store.set(name, value);
            *written = value;
        }
        // each half of a master light is lit by one warning computer; the check lights all four
        if moment.hold.iter().any(|(n, _)| n.starts_with("MASTER_")) {
            store.set("FWC_1_HEALTHY", 1.0);
            store.set("FWC_2_HEALTHY", 1.0);
        }
        if self.played != Some(index) {
            self.played = Some(index);
            if let Some(sound) = moment.play {
                lines.push(format!("@S\t{sound}\t"));
            }
        }
        store.set("TRAINER_CHECK_STEP", moment.step as f64);
    }

    fn finish(&mut self, store: &mut Store) {
        for (name, (own, _)) in BORROWED.iter().zip(&self.saved) {
            store.set(name, *own);
        }
        self.at = None;
        store.set("TRAINER_CHECK_STEP", 0.0);
    }
}
