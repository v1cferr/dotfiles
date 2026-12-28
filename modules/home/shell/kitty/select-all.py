"""select-all: select the whole window, scrollback included, and copy it. kitty has no action for
it (0.51.1, 28/12/2026). A full-screen app (vim, tmux) keeps its own history: only what shows."""

from kittens.tui.handler import result_handler


def main(args: list[str]) -> None:
    """Never runs, since the handler is no_ui, and kitty refuses a kitten that lacks it."""


@result_handler(no_ui=True)
def handle_result(args: list[str], answer: str, target_window_id: int, boss) -> None:
    window = boss.window_id_map.get(target_window_id)
    if window is None:
        return
    screen = window.screen
    # A selection's ends are viewport cells, so each one is set with its end of the history on screen.
    window.scroll_home()
    screen.start_selection(0, 0)
    window.scroll_end()
    screen.update_selection(screen.columns - 1, screen.lines - 1, False, True)
    window.copy_to_clipboard()  # selecting already copies here (copy_on_select), so this does too
