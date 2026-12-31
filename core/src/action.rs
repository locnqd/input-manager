//! The things a gesture can be set to do. The core only passes them on.

use std::ffi::CStr;

macro_rules! actions {
    ($($(#[$doc:meta])* $variant:ident = $number:literal, $name:literal;)*) => {
        /// What a gesture is set to do. Carrying it out is not the core's work.
        #[derive(Debug, Clone, Copy, PartialEq, Eq)]
        #[repr(i32)]
        pub enum Action {
            $($(#[$doc])* $variant = $number,)*
        }

        impl Action {
            /// Every action, in the order of its number.
            pub const ALL: &[Action] = &[$(Action::$variant),*];

            /// The name used in settings and lists, such as `paste`, for C.
            pub(crate) fn c_name(self) -> &'static CStr {
                match self { $(Action::$variant => $name,)* }
            }
        }
    };
}

// The numbers are part of the C layer: never give an old number a new meaning.
// `include/input_core.h` lists them too, and a test compares both lists.
actions! {
    /// Nothing: the gesture is not in use.
    None = 0, c"none";
    /// Click the middle mouse button.
    MiddleClick = 1, c"middle_click";
    /// Click the right mouse button.
    RightClick = 2, c"right_click";
    /// Search the web for the selected text, or open it if it is a link.
    SearchGoogle = 3, c"search_google";
    /// Close the tab in front.
    CloseTab = 4, c"close_tab";
    /// Open a new tab.
    NewTab = 5, c"new_tab";
    /// Open the tab again that was closed last.
    ReopenTab = 6, c"reopen_tab";
    /// Load the page again.
    RefreshPage = 7, c"refresh_page";
    /// Copy.
    Copy = 8, c"copy";
    /// Paste.
    Paste = 9, c"paste";
    /// Undo.
    Undo = 10, c"undo";
    /// Show all windows.
    MissionControl = 11, c"mission_control";
    /// Show the windows of the app in front.
    AppExpose = 12, c"app_expose";
    /// Show all apps.
    Launchpad = 13, c"launchpad";
    /// Open the system's search.
    Spotlight = 14, c"spotlight";
    /// Press the keys that the user chose for this gesture.
    CustomShortcut = 15, c"custom_shortcut";
}

impl Action {
    /// The name used in settings and lists, such as `paste`.
    pub fn name(self) -> &'static str {
        self.c_name().to_str().expect("action names are ASCII")
    }

    /// The action with this name.
    pub fn from_name(name: &str) -> Option<Action> {
        Self::ALL.iter().copied().find(|a| a.name() == name)
    }

    /// The action with this number.
    pub fn from_number(number: i32) -> Option<Action> {
        Self::ALL.iter().copied().find(|a| *a as i32 == number)
    }

    /// Whether anything happens at all.
    pub fn is_set(self) -> bool {
        self != Action::None
    }
}
