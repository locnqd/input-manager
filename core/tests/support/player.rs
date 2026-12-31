//! Plays touch frames to a core and wakes it on time, as the app does, but on
//! made-up time: hours pass in no time, and every run is the same.

use input_core::{Command, Core, Event, Frame, Gesture, ScrollBlock, Settings};

pub struct Player {
    core: Core,
    now: f64,
    wake_at: Option<f64>,
    /// Everything the core said, except its wishes to be woken.
    pub log: Vec<(f64, Command)>,
}

impl Player {
    pub fn new(settings: Settings) -> Self {
        Self {
            core: Core::new(settings),
            now: 0.0,
            wake_at: None,
            log: Vec::new(),
        }
    }

    /// Lets the time run to `at_ms`, with every wake-up on the way.
    pub fn wait_until(&mut self, at_ms: f64) {
        while let Some(wake_at) = self.wake_at.filter(|at| *at <= at_ms) {
            self.wake_at = None;
            self.send(wake_at, Event::Wake { at_ms: wake_at });
        }
        self.now = self.now.max(at_ms);
    }

    /// Lets the time run to `at_ms`, then hands in the frame.
    pub fn touch(&mut self, at_ms: f64, frame: Frame) {
        self.wait_until(at_ms);
        self.send(at_ms, Event::Touch { at_ms, frame });
    }

    fn send(&mut self, at_ms: f64, event: Event) {
        for command in self.core.handle(event) {
            match command {
                Command::WakeAfter { ms } => self.wake_at = Some(at_ms + ms),
                other => self.log.push((at_ms, other)),
            }
        }
    }

    /// The actions so far, each with its time.
    pub fn actions(&self) -> impl Iterator<Item = (f64, String)> + '_ {
        self.log.iter().filter_map(|(at, command)| match command {
            Command::RunAction { gesture, action } => {
                let what = match gesture {
                    Gesture::Tap { fingers, count } => format!("tap {fingers}F x{count}"),
                    Gesture::Swipe { fingers, direction } => {
                        format!("swipe {fingers}F {direction:?}")
                            .replace("Up", "up")
                            .replace("Down", "down")
                    }
                };
                Some((*at, format!("{what} -> {}", action.name())))
            }
            _ => None,
        })
    }

    /// What is blocked now, if nobody frees it by himself.
    #[allow(dead_code)] // only some tests ask
    pub fn blocked(&self) -> ScrollBlock {
        let last = self
            .log
            .iter()
            .rev()
            .find_map(|(_, command)| match command {
                Command::BlockScroll { block, .. } => Some(*block),
                _ => None,
            });
        last.unwrap_or(ScrollBlock::Nothing)
    }
}
