//! Lists the actions that a recording of touches leads to, one line for each
//! prompt of the recording. `docs/dev/how-to/compare-recordings.md` says how to
//! use it.

#[path = "../../tests/support/player.rs"]
mod player;

mod json;
mod recording;
mod settings_file;

use std::process::ExitCode;

use input_core::{Frame, Settings};
use player::Player;
use recording::{Prompt, Recording};

const USAGE: &str = "usage: list-actions RECORDING.jsonl [SETTINGS.json]";

fn main() -> ExitCode {
    let arguments: Vec<String> = std::env::args().skip(1).collect();
    let list = match arguments.as_slice() {
        [recording] => list_actions(recording, None),
        [recording, settings] => list_actions(recording, Some(settings)),
        _ => Err(USAGE.into()),
    };
    match list {
        Ok(list) => {
            print!("{list}");
            ExitCode::SUCCESS
        }
        Err(message) => {
            eprintln!("{message}");
            ExitCode::FAILURE
        }
    }
}

fn list_actions(recording: &str, settings: Option<&String>) -> Result<String, String> {
    let settings = match settings {
        Some(path) => settings_file::parse(&read(path)?).map_err(|e| format!("{path}: {e}"))?,
        None => Settings::default(),
    };
    let recording = Recording::parse(&read(recording)?).map_err(|e| format!("{recording}: {e}"))?;
    Ok(play(&recording, settings))
}

fn read(path: &str) -> Result<String, String> {
    std::fs::read_to_string(path).map_err(|e| format!("{path}: {e}"))
}

/// An action belongs to the prompt of the last frame before it.
fn play(recording: &Recording, settings: Settings) -> String {
    let mut player = Player::new(settings);
    let mut actions: Vec<(Prompt, String)> = Vec::new();
    let mut shown: Option<Prompt> = None;
    let mut collect = |player: &mut Player, prompt: Option<Prompt>| {
        let new: Vec<String> = player.actions().map(|(_, action)| action).collect();
        player.log.clear();
        if let Some(prompt) = prompt {
            actions.extend(new.into_iter().map(|action| (prompt, action)));
        }
    };
    for frame in &recording.frames {
        player.wait_until(frame.at_ms);
        collect(&mut player, shown);
        let (device, fingers, points) = (frame.device, frame.fingers, &frame.points[..]);
        let touch = Frame {
            device,
            fingers,
            points,
        };
        player.touch(frame.at_ms, touch);
        shown = Some(frame.prompt);
        collect(&mut player, shown);
    }
    player.wait_until(f64::MAX);
    collect(&mut player, shown);

    let mut list = String::new();
    for (prompt, kind) in &recording.prompts {
        let own = actions.iter().filter(|(p, _)| p == prompt);
        let own: Vec<&str> = own.map(|(_, action)| action.as_str()).collect();
        let result = if own.is_empty() {
            "nothing".into()
        } else {
            own.join("; ")
        };
        let redone = if recording.redone.contains(prompt) {
            " [redone]"
        } else {
            ""
        };
        let Prompt { number, attempt } = prompt;
        list += &format!("{number:02}.{attempt} {kind}{redone} | {result}\n");
    }
    list
}
