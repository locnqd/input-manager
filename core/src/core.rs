//! The front door: one event in, a list of commands out.

use crate::clock::{Clock, Reading};
use crate::trackpad::Trackpad;
use crate::{Command, Event, Settings};

/// Recognises gestures. Feed it every event, in order, from one place.
#[derive(Debug)]
pub struct Core {
    clock: Clock,
    trackpad: Trackpad,
    /// When the caller will wake us, as far as we asked for it.
    alarm_at: Option<f64>,
}

impl Core {
    /// A core that has seen nothing yet.
    pub fn new(settings: Settings) -> Self {
        Self {
            clock: Clock::default(),
            trackpad: Trackpad::new(settings.within_limits()),
            alarm_at: None,
        }
    }

    /// Takes one event and says what to do now, in this order.
    pub fn handle(&mut self, event: Event) -> Vec<Command> {
        let mut commands = Vec::new();
        let (now, time_is_valid) = match self.clock.read(event.at_ms()) {
            Reading::Now(now) => (now, true),
            Reading::Restarted(now) => {
                self.trackpad.forget_everything();
                self.alarm_at = None;
                (now, true)
            }
            Reading::Invalid => (self.clock.latest(), false),
        };

        // First what was due before this event, however late the wake-up is.
        self.trackpad.time_passed(now, &mut commands);
        match event {
            Event::Touch { frame, .. } if time_is_valid => {
                self.trackpad.frame(now, &frame, &mut commands);
            }
            Event::Touch { frame, .. } => self.trackpad.strange_frame(frame.device, &mut commands),
            Event::Wake { .. } => self.alarm_at = None,
        }
        self.trackpad.update_scroll_block(now, &mut commands);
        self.set_alarm(now, &mut commands);
        commands
    }

    /// Asks to be woken, unless we already will be early enough.
    fn set_alarm(&mut self, now: f64, commands: &mut Vec<Command>) {
        let Some(due_at) = self.trackpad.next_due(now) else {
            return;
        };
        let in_time = |alarm_at| now < alarm_at && alarm_at <= due_at;
        if !self.alarm_at.is_some_and(in_time) {
            self.alarm_at = Some(due_at);
            commands.push(Command::WakeAfter { ms: due_at - now });
        }
    }
}
