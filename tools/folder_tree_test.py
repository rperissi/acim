"""Drive the full-screen key loop without a terminal or a running share."""
import os
import shutil
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import cim


class Screen(object):
    def timeout(self, ms):
        pass

    def keypad(self, on):
        pass

    def refresh(self):
        pass

    def getch(self):
        return self.keys.pop(0)


def press(view, *keys):
    view.scr.keys = list(keys) + [ord("q")]
    view.run()


def paths(view):
    return [row[0] for row in view.tree_rows()]


def launch(root, folders):
    lib = cim.Library(root, False, 0, u"Test", False, None)
    lib.folders = folders
    view = cim.Tui(Screen(), lib)
    view.draw = lambda: None
    return view


def check(tmp):
    cim.cache_root = lambda: os.path.join(tmp, u"cache")
    cim.curses.curs_set = lambda n: None
    cim.curses.has_colors = lambda: False
    left, right = cim.curses.KEY_LEFT, cim.curses.KEY_RIGHT
    down = cim.curses.KEY_DOWN
    root = os.path.join(tmp, u"Library")
    os.mkdir(root)
    folders = [u"Games", u"Games/GS", u"Games/GS/Action", u"Tools", u"Tools/Caf\u00e9"]
    top = [u"", u"Games", u"Tools"]
    view = launch(root, folders)
    assert paths(view) == top
    press(view, down, right, down, 13, cim.curses.KEY_UP, left)
    assert paths(view) == top
    view = launch(root, folders)
    press(view, down, right)
    assert paths(view) == [u""] + folders[:4]
    assert paths(launch(os.path.join(tmp, u"Other"), folders)) == top
    press(view, down, down, ord("-"))
    assert view.cur_row()[1] == u"Games"
    assert paths(launch(root, folders)) == top
    press(view, down, ord("+"))
    assert view.cur_row()[1] == u"Tools"
    press(view, left)
    view = launch(root, folders + [u"New", u"New/Sub"])
    assert paths(view) == [u""] + folders[:4] + [u"New", u"New/Sub"]
    press(view, down, down, down, down, down, down, down)
    assert view.cur_row()[0] == u"local"
    press(view, ord("-"), ord("+"))
    assert view.cur_row()[:2] == (u"local", u"off")
    assert paths(launch(root, folders)) == [u""] + folders
    assert not os.listdir(root)
    f = open(view.tree_file, "wb")
    f.write(cim.tob(u'{"exceptions":'))
    f.close()
    assert paths(launch(root, folders)) == top


if __name__ == "__main__":
    scratch = cim.fs_text(tempfile.mkdtemp())
    try:
        check(scratch)
        cim._json = None
        small = os.path.join(scratch, u"small")
        os.mkdir(small)
        check(small)
        sys.stdout.write("Folder tree passed with both JSON readers\n")
    finally:
        shutil.rmtree(scratch)
