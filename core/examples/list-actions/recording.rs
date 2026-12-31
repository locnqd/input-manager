//! Reads a recording: one JSON object on each line, the first one a header.
//! Its format is described in `docs/dev/how-to/compare-recordings.md`.

use input_core::Point;

use crate::json::Json;

/// What the person was asked to do, and which attempt this is.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Prompt {
    pub number: u32,
    pub attempt: u32,
}

pub struct RecordedFrame {
    pub prompt: Prompt,
    pub at_ms: f64,
    pub device: u64,
    pub fingers: i32,
    pub points: Vec<Point>,
}

#[derive(Default)]
pub struct Recording {
    pub prompts: Vec<(Prompt, String)>,
    pub redone: Vec<Prompt>,
    pub frames: Vec<RecordedFrame>,
}

impl Recording {
    pub fn parse(text: &str) -> Result<Self, String> {
        let mut recording = Recording::default();
        for (index, line) in text.lines().enumerate() {
            recording
                .add_line(index, line)
                .map_err(|e| format!("line {}: {e}", index + 1))?;
        }
        Ok(recording)
    }

    fn add_line(&mut self, index: usize, line: &str) -> Result<(), String> {
        let line = Json::parse(line)?;
        let kind = line.field("type")?.text()?;
        if (index == 0) != (kind == "header") {
            return Err("the first line, and no other, has to be the header".into());
        }
        match kind {
            "header" if line.field("format")?.number()? == 1.0 => {}
            "header" => return Err("unknown format".into()),
            "prompt" => {
                let kind = line.field("kind")?.text()?.to_string();
                self.prompts.push((prompt(&line)?, kind));
            }
            "redo" => self.redone.push(prompt(&line)?),
            "frame" => self.frames.push(frame(&line)?),
            "end" => {}
            other => return Err(format!("unknown type {other}")),
        }
        Ok(())
    }
}

fn prompt(line: &Json) -> Result<Prompt, String> {
    Ok(Prompt {
        number: line.field("prompt")?.number()? as u32,
        attempt: line.field("attempt")?.number()? as u32,
    })
}

fn frame(line: &Json) -> Result<RecordedFrame, String> {
    let point = |pair: &Json| match pair.list()? {
        [x, y] => Ok(Point {
            x: coordinate(x)?,
            y: coordinate(y)?,
        }),
        _ => Err("a position needs two numbers".to_string()),
    };
    Ok(RecordedFrame {
        prompt: prompt(line)?,
        at_ms: line.field("t")?.number()? * 1000.0,
        device: line.field("device")?.number()? as u64,
        fingers: line.field("n")?.number()? as i32,
        points: line
            .field("p")?
            .list()?
            .iter()
            .map(point)
            .collect::<Result<_, _>>()?,
    })
}

/// JSON has no NaN, so the recording says null.
fn coordinate(value: &Json) -> Result<f32, String> {
    match value {
        Json::Null => Ok(f32::NAN),
        other => Ok(other.number()? as f32),
    }
}
