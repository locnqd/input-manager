//! Reads settings for this tool. What the file leaves out keeps its default.

use input_core::{Action, Settings, SwipeGroup, TapGroup};

use crate::json::Json;

pub fn parse(text: &str) -> Result<Settings, String> {
    let mut settings = Settings::default();
    for (name, value) in Json::parse(text)?.fields()? {
        let (taps, swipes) = (&mut settings.taps, &mut settings.swipes);
        match name.as_str() {
            "tap_window_ms" => taps.window_ms = value.number()?,
            "tap_shorter_than_ms" => taps.shorter_than_ms = value.number()?,
            "tap_moves_less_than" => taps.moves_less_than = value.number()? as f32,
            "three_finger_taps" => taps.three = tap_group(value)?,
            "four_finger_taps" => taps.four = tap_group(value)?,
            "five_finger_taps" => taps.five = tap_group(value)?,
            "three_finger_swipes" => swipes.three = swipe_group(value)?,
            "four_finger_swipes" => swipes.four = swipe_group(value)?,
            other => return Err(format!("unknown setting {other}")),
        }
    }
    Ok(settings)
}

/// Such as `["copy", "undo", "none"]`: for one, two and three taps.
fn tap_group(value: &Json) -> Result<TapGroup, String> {
    match value.list()? {
        [once, twice, three_times] => Ok(TapGroup {
            enabled: true,
            actions: [action(once)?, action(twice)?, action(three_times)?],
        }),
        _ => Err("taps need three actions".into()),
    }
}

/// Such as `["new_tab", "close_tab"]`: for up and down.
fn swipe_group(value: &Json) -> Result<SwipeGroup, String> {
    match value.list()? {
        [up, down] => Ok(SwipeGroup {
            enabled: true,
            up: action(up)?,
            down: action(down)?,
        }),
        _ => Err("swipes need two actions".into()),
    }
}

fn action(value: &Json) -> Result<Action, String> {
    let name = value.text()?;
    Action::from_name(name).ok_or_else(|| format!("unknown action {name}"))
}
