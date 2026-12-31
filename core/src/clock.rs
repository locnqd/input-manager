//! Makes one steady time out of the times that the events carry.

/// Two sources of events may disagree by a little. More than this is no longer
/// a little: the clock itself started anew.
const RESTART_MS: f64 = 1000.0;

/// Trackpads report in steps of 8 ms, so a time often lies exactly on a limit.
/// What is lost in calculating must not decide then.
const ROUNDING_MS: f64 = 0.001;

/// Whether so long is within the limit. The limit itself is.
pub(crate) fn at_most(ms: f64, limit: f64) -> bool {
    ms <= limit + ROUNDING_MS
}

/// Whether the limit is reached.
pub(crate) fn at_least(ms: f64, limit: f64) -> bool {
    at_most(limit, ms)
}

/// The latest time seen.
#[derive(Debug, Default)]
pub(crate) struct Clock {
    latest: Option<f64>,
}

/// What an event's time means.
#[derive(Debug, PartialEq)]
pub(crate) enum Reading {
    /// It is now this late. Never earlier than the reading before.
    Now(f64),
    /// The clock went back a long way. It is now this late, and every time
    /// remembered from before is worthless.
    Restarted(f64),
    /// Not a time at all.
    Invalid,
}

impl Clock {
    pub(crate) fn read(&mut self, at_ms: f64) -> Reading {
        if !at_ms.is_finite() {
            return Reading::Invalid;
        }
        let latest = self.latest.unwrap_or(at_ms);
        if at_ms < latest - RESTART_MS {
            self.latest = Some(at_ms);
            return Reading::Restarted(at_ms);
        }
        let now = at_ms.max(latest);
        self.latest = Some(now);
        Reading::Now(now)
    }

    /// The latest time seen, for an event that has none of its own.
    pub(crate) fn latest(&self) -> f64 {
        self.latest.unwrap_or(0.0)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn small_steps_back_are_evened_out_and_large_ones_restart() {
        let mut clock = Clock::default();
        assert_eq!(clock.read(f64::NAN), Reading::Invalid);
        assert_eq!(clock.read(5000.0), Reading::Now(5000.0));
        assert_eq!(clock.read(4990.0), Reading::Now(5000.0));
        assert_eq!(clock.read(f64::INFINITY), Reading::Invalid);
        assert_eq!(clock.read(100.0), Reading::Restarted(100.0));
        assert_eq!(clock.read(101.0), Reading::Now(101.0));
    }
}
