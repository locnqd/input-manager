//! Follows one trackpad at a time, so that fingers on two trackpads are never
//! mistaken for one hand.

/// The trackpad that is touched first is followed until its fingers are up.
/// A touch that begins elsewhere in the meantime is skipped to its end.
#[derive(Debug, Default)]
pub(crate) struct Devices {
    current: Option<u64>,
    skipped: Vec<u64>,
}

impl Devices {
    /// Whether a report of this trackpad counts. `touched`: it has fingers on it.
    pub(crate) fn follows(&mut self, device: u64, touched: bool) -> bool {
        if self.skipped.contains(&device) {
            if !touched {
                self.skipped.retain(|d| *d != device);
            }
            return false;
        }
        match self.current {
            Some(current) if current != device => {
                if touched {
                    self.skipped.push(device);
                }
                false
            }
            _ => {
                let was_followed = self.current.is_some();
                self.current = touched.then_some(device);
                was_followed || touched
            }
        }
    }

    /// Skips the rest of the touch that is followed now.
    pub(crate) fn leave_current(&mut self) {
        if let Some(device) = self.current.take() {
            self.skip_until_lifted(device);
        }
    }

    /// Skips this trackpad until nothing touches it.
    pub(crate) fn skip_until_lifted(&mut self, device: u64) {
        if !self.skipped.contains(&device) {
            self.skipped.push(device);
        }
    }
}
