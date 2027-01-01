// The C layer around the Rust core. Written by hand, and kept in step with
// core/src/c_api.rs: change both together. Tests compare the two.
//
// Rules for the caller:
// - Use one core from one thread at a time, and hand in events in their order.
// - Strings belong to the core and live forever. Everything else is a copy.
// - INPUT_CORE_PANICKED: the core met a fault of its own. The app goes on.
//   Free this core and create a new one.
// - Whenever you free or replace a core, for whatever reason, unblock scrolling
//   first. The next core begins with nothing blocked, and does not know what
//   the one before it blocked.
// - A new core takes fingers that are already down for a new touch. If a touch
//   may be going on, leave out the reports of that trackpad until it has no
//   finger on it.

#ifndef INPUT_CORE_H
#define INPUT_CORE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct InputCore InputCore;

typedef enum : int32_t {
    INPUT_CORE_OK = 0,
    INPUT_CORE_INVALID_ARGUMENT = 1,
    INPUT_CORE_PANICKED = 2,
} InputCoreStatus;

typedef enum : int32_t {
    INPUT_CORE_ACTION_NONE = 0,
    INPUT_CORE_ACTION_MIDDLE_CLICK = 1,
    INPUT_CORE_ACTION_RIGHT_CLICK = 2,
    INPUT_CORE_ACTION_SEARCH_GOOGLE = 3,
    INPUT_CORE_ACTION_CLOSE_TAB = 4,
    INPUT_CORE_ACTION_NEW_TAB = 5,
    INPUT_CORE_ACTION_REOPEN_TAB = 6,
    INPUT_CORE_ACTION_REFRESH_PAGE = 7,
    INPUT_CORE_ACTION_COPY = 8,
    INPUT_CORE_ACTION_PASTE = 9,
    INPUT_CORE_ACTION_UNDO = 10,
    INPUT_CORE_ACTION_MISSION_CONTROL = 11,
    INPUT_CORE_ACTION_APP_EXPOSE = 12,
    INPUT_CORE_ACTION_LAUNCHPAD = 13,
    INPUT_CORE_ACTION_SPOTLIGHT = 14,
    INPUT_CORE_ACTION_CUSTOM_SHORTCUT = 15,
} InputCoreAction;

// MARK: Settings. core/src/settings.rs explains each one.
//
// Numbers beyond their limits are brought within them. An action that would do
// nothing, such as a custom shortcut without a key, has to be handed in as
// INPUT_CORE_ACTION_NONE: the core cannot know, and would wait for it.

typedef struct {
    bool enabled;
    InputCoreAction once;
    InputCoreAction twice;
    InputCoreAction three_times;
} InputCoreTapGroup;

typedef struct {
    bool enabled;
    InputCoreAction up;
    InputCoreAction down;
} InputCoreSwipeGroup;

typedef struct {
    double tap_longer_than_ms;
    double tap_at_most_ms;
    double tap_window_ms;
    double swipe_at_least_ms;
    double swipe_at_most_ms;
    double swipe_one_report_ms;
    double scroll_opening_ms;
    double scroll_momentum_ms;
    float tap_moves_less_than;
    float swipe_distance;
    float swipe_straightness;
    float swipe_movement_begins_at;
    InputCoreTapGroup three_finger_taps;
    InputCoreTapGroup four_finger_taps;
    InputCoreTapGroup five_finger_taps;
    InputCoreSwipeGroup three_finger_swipes;
    InputCoreSwipeGroup four_finger_swipes;
    bool block_scroll_during_swipes;
} InputCoreSettings;

// MARK: What goes in

typedef struct {
    float x; // 0 is the left edge, 1 the right one
    float y; // 0 is the edge near the user, 1 the far one
} InputCorePoint;

// MARK: What comes out

typedef enum : int32_t {
    INPUT_CORE_RUN_TAP_ACTION = 1,   // action, fingers, tap_count
    INPUT_CORE_RUN_SWIPE_ACTION = 2, // action, fingers, swipe_is_up
    INPUT_CORE_BLOCK_SCROLL = 3,     // scroll_block, block_at_most_ms
    INPUT_CORE_WAKE_AFTER = 4,       // wake_after_ms; replaces the one before
    INPUT_CORE_TOUCH_DATA_UNUSABLE = 5,
} InputCoreCommandKind;

typedef enum : int32_t {
    INPUT_CORE_BLOCK_NOTHING = 0,
    INPUT_CORE_BLOCK_MOMENTUM = 1,
    INPUT_CORE_BLOCK_EVERYTHING = 2,
} InputCoreScrollBlock;

// Only the fields named beside the kind mean something.
typedef struct {
    double wake_after_ms;
    double block_at_most_ms; // free scrolling then, whatever else happens
    InputCoreCommandKind kind;
    InputCoreAction action;
    InputCoreScrollBlock scroll_block;
    uint8_t fingers;
    uint8_t tap_count;
    bool swipe_is_up;
} InputCoreCommand;

// One event never gives more commands than this.
#define INPUT_CORE_MOST_COMMANDS 8

// MARK: Changing keys. core/src/keyboard.rs explains it.
//
// A key is its place in the list of the core, from 0 on. Settings name it by
// its name, as a place can be another one in the next version.

typedef struct {
    int32_t from; // the key that is pressed
    int32_t to;   // what it does then
} InputCoreKeyChange;

// One line of the table that macOS keeps for a keyboard, in its numbers.
typedef struct {
    uint64_t from;
    uint64_t to;
} InputCoreKeyLine;

// A line that we put in.
typedef struct {
    InputCoreKeyLine line;
    uint64_t pushed_aside; // where another program had sent this key before
    bool has_pushed_aside;
} InputCoreOwnKeyLine;

typedef enum : int32_t {
    INPUT_CORE_KEEP_TABLE = 0,   // right as it is; ours
    INPUT_CORE_SET_TABLE = 1,    // table, ours
    INPUT_CORE_TABLE_BLOCKED = 2 // lines of another program need the permission
} InputCoreKeyPlanKind;

typedef struct {
    InputCoreKeyPlanKind kind;
    size_t table_count;
    size_t ours_count;
} InputCoreKeyPlan;

#define INPUT_CORE_MOST_LINES_OF_A_KEY 2
#define INPUT_CORE_MOST_LOST_KEYS 5

_Static_assert(sizeof(InputCoreKeyChange) == 8, "keep in step with c_api.rs");
_Static_assert(sizeof(InputCoreKeyLine) == 16, "keep in step with c_api.rs");
_Static_assert(sizeof(InputCoreOwnKeyLine) == 32, "keep in step with c_api.rs");
_Static_assert(sizeof(InputCoreKeyPlan) == 24, "keep in step with c_api.rs");
_Static_assert(sizeof(InputCoreSettings) == 160, "keep in step with c_api.rs");
_Static_assert(sizeof(InputCoreCommand) == 32, "keep in step with c_api.rs");

// Where each field begins, so that no two can change places unnoticed.
#define INPUT_CORE_PLACE(type, field, place) \
    _Static_assert(offsetof(type, field) == place, "keep in step with c_api.rs")
INPUT_CORE_PLACE(InputCorePoint, x, 0);
INPUT_CORE_PLACE(InputCorePoint, y, 4);
INPUT_CORE_PLACE(InputCoreTapGroup, enabled, 0);
INPUT_CORE_PLACE(InputCoreTapGroup, once, 4);
INPUT_CORE_PLACE(InputCoreTapGroup, twice, 8);
INPUT_CORE_PLACE(InputCoreTapGroup, three_times, 12);
INPUT_CORE_PLACE(InputCoreSwipeGroup, enabled, 0);
INPUT_CORE_PLACE(InputCoreSwipeGroup, up, 4);
INPUT_CORE_PLACE(InputCoreSwipeGroup, down, 8);
INPUT_CORE_PLACE(InputCoreSettings, tap_longer_than_ms, 0);
INPUT_CORE_PLACE(InputCoreSettings, tap_at_most_ms, 8);
INPUT_CORE_PLACE(InputCoreSettings, tap_window_ms, 16);
INPUT_CORE_PLACE(InputCoreSettings, swipe_at_least_ms, 24);
INPUT_CORE_PLACE(InputCoreSettings, swipe_at_most_ms, 32);
INPUT_CORE_PLACE(InputCoreSettings, swipe_one_report_ms, 40);
INPUT_CORE_PLACE(InputCoreSettings, scroll_opening_ms, 48);
INPUT_CORE_PLACE(InputCoreSettings, scroll_momentum_ms, 56);
INPUT_CORE_PLACE(InputCoreSettings, tap_moves_less_than, 64);
INPUT_CORE_PLACE(InputCoreSettings, swipe_distance, 68);
INPUT_CORE_PLACE(InputCoreSettings, swipe_straightness, 72);
INPUT_CORE_PLACE(InputCoreSettings, swipe_movement_begins_at, 76);
INPUT_CORE_PLACE(InputCoreSettings, three_finger_taps, 80);
INPUT_CORE_PLACE(InputCoreSettings, four_finger_taps, 96);
INPUT_CORE_PLACE(InputCoreSettings, five_finger_taps, 112);
INPUT_CORE_PLACE(InputCoreSettings, three_finger_swipes, 128);
INPUT_CORE_PLACE(InputCoreSettings, four_finger_swipes, 140);
INPUT_CORE_PLACE(InputCoreSettings, block_scroll_during_swipes, 152);
INPUT_CORE_PLACE(InputCoreCommand, wake_after_ms, 0);
INPUT_CORE_PLACE(InputCoreCommand, block_at_most_ms, 8);
INPUT_CORE_PLACE(InputCoreCommand, kind, 16);
INPUT_CORE_PLACE(InputCoreCommand, action, 20);
INPUT_CORE_PLACE(InputCoreCommand, scroll_block, 24);
INPUT_CORE_PLACE(InputCoreCommand, fingers, 28);
INPUT_CORE_PLACE(InputCoreCommand, tap_count, 29);
INPUT_CORE_PLACE(InputCoreCommand, swipe_is_up, 30);
INPUT_CORE_PLACE(InputCoreKeyChange, from, 0);
INPUT_CORE_PLACE(InputCoreKeyChange, to, 4);
INPUT_CORE_PLACE(InputCoreKeyLine, from, 0);
INPUT_CORE_PLACE(InputCoreKeyLine, to, 8);
INPUT_CORE_PLACE(InputCoreOwnKeyLine, line, 0);
INPUT_CORE_PLACE(InputCoreOwnKeyLine, pushed_aside, 16);
INPUT_CORE_PLACE(InputCoreOwnKeyLine, has_pushed_aside, 24);
INPUT_CORE_PLACE(InputCoreKeyPlan, kind, 0);
INPUT_CORE_PLACE(InputCoreKeyPlan, table_count, 8);
INPUT_CORE_PLACE(InputCoreKeyPlan, ours_count, 16);
#undef INPUT_CORE_PLACE

// MARK: Functions

InputCoreSettings input_core_default_settings(void);

// Brings each number to the nearest one that makes sense, as a core does with
// its settings anyway. Changes nothing if there is an unknown action.
InputCoreStatus input_core_limit_settings(InputCoreSettings *_Nonnull settings);

// NULL if the settings hold an unknown action.
InputCore *_Nullable input_core_create(const InputCoreSettings *_Nonnull settings);

void input_core_free(InputCore *_Nullable core);

// A trackpad reported its fingers. `points` may be NULL if `point_count` is 0.
// `commands` has room for INPUT_CORE_MOST_COMMANDS. `command_count` says how
// many were written, and is 0 unless the status is INPUT_CORE_OK.
InputCoreStatus input_core_touch(InputCore *_Nonnull core, double at_ms, uint64_t device,
                                 int32_t fingers, const InputCorePoint *_Nullable points,
                                 size_t point_count, InputCoreCommand *_Nonnull commands,
                                 size_t *_Nonnull command_count);

// The time that INPUT_CORE_WAKE_AFTER asked for is over.
InputCoreStatus input_core_wake(InputCore *_Nonnull core, double at_ms,
                                InputCoreCommand *_Nonnull commands,
                                size_t *_Nonnull command_count);

// The name used in settings, such as "paste". NULL for an unknown action.
const char *_Nullable input_core_action_name(InputCoreAction action);

// The name used in settings, such as "left_command". NULL beyond the last key.
const char *_Nullable input_core_key_name(int32_t key);

// Whether macOS lets only apps with Input Monitoring change what it does.
bool input_core_key_is_restricted(int32_t key);

// Which of Command, Escape, Return, Delete and Space no key gives any more.
// `lost` has room for INPUT_CORE_MOST_LOST_KEYS.
InputCoreStatus input_core_lost_keys(const InputCoreKeyChange *_Nullable changes,
                                     size_t change_count, int32_t *_Nonnull lost,
                                     size_t *_Nonnull lost_count);

// Which changes cannot count without the permission: those of restricted keys, and
// those that swap places with one. `waiting` has room for change_count answers.
InputCoreStatus input_core_waiting_changes(const InputCoreKeyChange *_Nullable changes,
                                           size_t change_count, bool *_Nonnull waiting);

// What has to become of a table. `ours` are the lines that we may have put in
// earlier. Without `may_restricted`, the waiting changes are left out.
// `new_table` has room for table_count + INPUT_CORE_MOST_LINES_OF_A_KEY *
// change_count lines, `new_ours` for INPUT_CORE_MOST_LINES_OF_A_KEY *
// change_count. Nothing is written unless the status is INPUT_CORE_OK.
InputCoreStatus input_core_plan_keys(
    const InputCoreKeyLine *_Nullable table, size_t table_count,
    const InputCoreOwnKeyLine *_Nullable ours, size_t ours_count,
    const InputCoreKeyChange *_Nullable changes, size_t change_count, bool may_restricted,
    InputCoreKeyLine *_Nonnull new_table, InputCoreOwnKeyLine *_Nonnull new_ours,
    InputCoreKeyPlan *_Nonnull answer);

#endif
