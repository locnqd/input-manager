//! The reasoning of Input Manager: events go in, commands come out.
//!
//! The core has no clock, no threads, no input or output, and does not know
//! which system it runs on. Each [`Event`] carries its own time, and the answer
//! is a list of [`Command`]s that somebody else carries out. The same events
//! therefore always give the same commands.
//!
//! Start reading at [`Core::handle`], then `trackpad.rs`. Changing keys stands apart
//! in `keyboard.rs`: [`plan`] says what has to become of a keyboard's table.

mod action;
mod c_api;
mod clock;
mod command;
mod core;
mod event;
mod gesture;
mod keyboard;
mod settings;
mod trackpad;

pub use action::Action;
pub use command::{Command, ScrollBlock};
pub use core::Core;
pub use event::{Event, Frame, Point};
pub use gesture::{Direction, Gesture};
pub use keyboard::{Key, KeyChange, Line, OwnLine, Plan, lost_keys, plan, waits};
pub use settings::{ScrollSettings, Settings, SwipeGroup, SwipeSettings, TapGroup, TapSettings};
