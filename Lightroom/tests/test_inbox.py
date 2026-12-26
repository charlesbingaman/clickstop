"""Runs the Lightroom plug-in against a small stand-in for Lightroom.

    pip install lupa && python3 Lightroom/tests/test_inbox.py
"""
import os
import pathlib
import shutil
import tempfile

from lupa.lua51 import LuaRuntime

PLUGIN = pathlib.Path(__file__).parent.parent / "Clickstop.lrplugin"

STAND_IN = """
local home, plugin, fs = ...
package.path = plugin .. '/?.lua'
world = { photos = {}, sets = {}, busy = false, broken = nil, sleeps = 0, clock = 100, inWrite = false }

local function collection(name)
  return { name = name, photos = {}, getName = function(self) return self.name end,
    addPhotos = function(self, list)
      assert(world.inWrite)
      for _, p in ipairs(list) do self.photos[#self.photos + 1] = p.path end
    end }
end
local catalog = {}
function catalog:withWriteAccessDo(_, action)
  assert(not world.inWrite, 'nested write')
  if world.busy then return 'aborted' end
  world.inWrite = true
  local ok, problem = pcall(action)
  world.inWrite = false
  if not ok then error(problem, 0) end
  return 'executed'
end
function catalog:findPhotoByPath(path) return world.photos[path] end
function catalog:addPhoto(path, other, position)
  assert(world.inWrite)
  if world.broken == path then error('damaged file') end
  assert(not world.photos[path], 'already there')
  world.photos[path] = { path = path, other = other and other.path, position = position, marks = {},
    setRawMetadata = function(self, key, value) assert(world.inWrite); self.marks[key] = value end,
    getFormattedMetadata = function(self, key) return self.marks[key] or '' end,
    applyDevelopPreset = function(self, preset) assert(world.inWrite); self.presets = (self.presets or '') .. preset.name end,
    applyDevelopSettings = function(self, settings, title)
      assert(world.inWrite and title == 'Adjusted in Clickstop')
      self.develop = settings
    end,
    keywords = {}, addKeyword = function(self, word) assert(world.inWrite); self.keywords[#self.keywords + 1] = word.name end }
  return world.photos[path]
end
function catalog:createKeyword(name, synonyms, isExported, parent, returnsExisting)
  assert(world.inWrite and isExported and returnsExisting and #synonyms == 0 and not parent)
  return { name = name }
end
function catalog:getChildCollectionSets() return world.sets end
function catalog:createCollectionSet(name)
  assert(world.inWrite)
  local set = { name = name, children = {}, getName = function(self) return self.name end,
    getChildCollections = function(self) return self.children end }
  world.sets[#world.sets + 1] = set
  return set
end
function catalog:createCollection(name, parent)
  assert(world.inWrite)
  local c = collection(name)
  parent.children[#parent.children + 1] = c
  return c
end
local function preset(id, name)
  return { name = name, getName = function() return name end, getUuid = function() return id end }
end
local presets = { preset('u-1', 'Soft\\tskin'), preset('u-2', 'Punch') }
local modules = {
  LrApplication = { activeCatalog = function() return catalog end,
    developPresetByUuid = function(id) for _, p in ipairs(presets) do if p:getUuid() == id then return p end end end,
    developPresetFolders = function()
      return { { getName = function() return 'Studio' end, getDevelopPresets = function() return presets end } }
    end },
  LrDate = { currentTime = function() return world.clock end },
  LrPathUtils = { getStandardFilePath = function() return home end, leafName = fs.leaf, extension = fs.extension },
  LrFileUtils = { files = function(path)
      local list, i = fs.files(path), 0
      return function() i = i + 1; return list[i] end
    end, exists = fs.exists, delete = fs.delete, move = fs.move, createAllDirectories = fs.mkdir },
  LrTasks = { pcall = pcall, startAsyncTask = function(f) f() end, sleep = function(s)
      world.sleeps = world.sleeps + 1
      world.clock = world.clock + s
      if world.onSleep then world.onSleep(world.sleeps) end
    end },
}
function import(name) return assert(modules[name], name) end
return require 'Inbox'
"""


class Files:
    leaf = staticmethod(os.path.basename)
    exists = staticmethod(lambda p: "file" if os.path.exists(p) else False)
    delete = staticmethod(os.remove)
    move = staticmethod(os.rename)
    mkdir = staticmethod(lambda p: os.makedirs(p, exist_ok=True))
    extension = staticmethod(lambda p: os.path.splitext(p)[1][1:])

    @staticmethod
    def files(path):
        names = [os.path.join(path, name) for name in os.listdir(path)]
        return lua.table_from(name for name in names if os.path.isfile(name))


home = pathlib.Path(tempfile.mkdtemp())
inbox = home / "Library/Application Support/Clickstop/Lightroom"
inbox.mkdir(parents=True)
lua = LuaRuntime(unpack_returned_tuples=True)
plugin = lua.execute(STAND_IN, str(home), str(PLUGIN), Files)
world = lua.globals().world
always = lua.eval("function() return true end")


def note(order, name, set_name="Pears", exists=True):
    photo = home / name
    if exists:
        photo.touch()
    (inbox / f"{order:03}.job").write_text(f"photo={photo}\nshoot=2026-12-24 Étude\nset={set_name}\n")
    return str(photo)


def jobs():
    return sorted(p.name for p in inbox.glob("*.job"))


try:
    # A pair is stacked with the RAW on top, in the order taken, in one collection.
    raw, jpeg = note(2, "a_0001.CR3"), note(1, "a_0001.JPG")
    plugin.work(always)
    assert jobs() == []
    assert world.photos[raw].other == jpeg and world.photos[raw].position == "above"
    shoot = world.sets[1]
    assert (shoot.name, shoot.children[1].name) == ("2026-12-24 Étude", "Pears")
    assert list(shoot.children[1].photos.values()) == [jpeg, raw]

    # The same shoot and set are found again, and no set at all gets its own collection.
    note(3, "a_0002.JPG"), note(4, "a_0003.JPG", set_name="")
    plugin.work(always)
    assert len(world.sets) == 1 and [c.name for c in shoot.children.values()] == ["Pears", "All photos"]

    # A busy catalog keeps every job, and no attempt is counted.
    note(5, "a_0004.JPG")
    world.busy = True
    for _ in range(5):
        plugin.work(always)
    assert jobs() == ["005.job"]
    world.busy = False

    # An unplugged drive keeps its job and does not hold up the others.
    note(4, "gone.JPG", exists=False)
    plugin.work(always)
    assert jobs() == ["004.job"]

    # A bad photo is set aside after three attempts.
    world.broken = note(6, "bad.JPG")
    plugin.work(always), plugin.work(always)
    assert jobs() == ["004.job", "006.job"]
    plugin.work(always)
    assert jobs() == ["004.job"] and "damaged file" in (inbox / "failed/006.job.txt").read_text()

    # A photo already in the catalog is only added to its collection.
    note(7, "a_0001.JPG", set_name="Plums")
    plugin.work(always)
    assert jobs() == ["004.job"]

    # Marks reach a photo in the catalog, can be taken away again, and never add a photo.
    (inbox / "008.job").write_text(f"photo={raw}\npick=-1\nrating=4\ncolor=red\n")
    absent = home / "absent.JPG"
    absent.touch()
    (inbox / "009.job").write_text(f"photo={absent}\npick=1\nrating=0\ncolor=none\n")
    plugin.work(always)
    assert jobs() == ["004.job"] and dict(world.photos[raw].marks) == {"rating": 4, "colorNameForLabel": "red", "pickStatus": -1}
    assert world.photos[str(absent)] is None
    (inbox / "010.job").write_text(f"photo={raw}\npick=0\nrating=0\ncolor=none\n")
    plugin.work(always)
    assert dict(world.photos[raw].marks) == {"colorNameForLabel": "none", "pickStatus": 0}

    # Copyright, caption and keywords reach the photo, also one that is already in the catalog.
    assert dict(world.photos[jpeg].marks) == {}
    (inbox / "011.job").write_text(
        f"photo={jpeg}\nshoot=2026-12-24 Étude\nset=Pears\ncreator=C\ncopyright=© C = 2026\ncaption=Pears\nkeywords=fruit,still life\n")
    plugin.work(always)
    assert dict(world.photos[jpeg].marks) == {
        "creator": "C", "copyright": "© C = 2026", "copyrightState": "copyrighted", "caption": "Pears"}
    assert list(world.photos[jpeg].keywords.values()) == ["fruit", "still life"]

    # What the Mac saw fills in an empty caption, never replaces one, and never adds a photo.
    (inbox / "012.job").write_text(f"photo={jpeg}\nwords=yes\ncaption=Three pears\nkeywords=pear,table\n")
    (inbox / "013.job").write_text(f"photo={raw}\nwords=yes\ncaption=Three pears\n")
    (inbox / "014.job").write_text(f"photo={absent}\nwords=yes\nkeywords=pear\n")
    plugin.work(always)
    assert jobs() == ["004.job"] and world.photos[str(absent)] is None
    assert world.photos[jpeg].marks.caption == "Pears" and world.photos[raw].marks.caption == "Three pears"
    assert list(world.photos[jpeg].keywords.values()) == ["fruit", "still life", "pear", "table"]

    # A preset is applied once, when the photo is added, and a preset that is gone does not stop the photo.
    def styled(order, name, preset):
        photo = note(order, name)
        path = inbox / f"{order:03}.job"
        path.write_text(path.read_text() + f"preset={preset}\n")
        return photo

    fresh = styled(12, "b_0001.CR3", "u-2")
    plugin.work(always)
    assert world.photos[fresh].presets == "Punch"
    styled(13, "b_0001.CR3", "u-1"), styled(14, "a_0001.JPG", "u-1")
    lost = styled(15, "b_0002.CR3", "u-9")
    plugin.work(always)
    assert jobs() == ["004.job"] and world.photos[fresh].presets == "Punch" and world.photos[jpeg].presets is None
    assert world.photos[lost] is not None and world.photos[lost].presets is None

    # A look becomes settings of the Develop module, can be taken away again, and never adds a photo.
    whole = {"HasCrop": False, "CropLeft": 0, "CropTop": 0, "CropRight": 1, "CropBottom": 1, "CropAngle": 0}
    (inbox / "016.job").write_text(f"photo={raw}\nlook=yes\nexposure=0.33\nkelvin=5600\ntint=-4\nleft=0.1\ntop=0.2\nright=0.9\nbottom=0.8\n")
    (inbox / "017.job").write_text(f"photo={jpeg}\nlook=yes\nexposure=-1\nwarmth=20\ntint=5\n")
    (inbox / "018.job").write_text(f"photo={absent}\nlook=yes\nexposure=1\n")
    plugin.work(always)
    assert jobs() == ["004.job"] and world.photos[str(absent)] is None
    assert dict(world.photos[raw].develop) == {
        "Exposure2012": 0.33, "WhiteBalance": "Custom", "Temperature": 5600, "Tint": -4,
        "HasCrop": True, "CropLeft": 0.1, "CropTop": 0.2, "CropRight": 0.9, "CropBottom": 0.8, "CropAngle": 0}
    assert dict(world.photos[jpeg].develop) == {
        "Exposure2012": -1, "WhiteBalance": "Custom", "IncrementalTemperature": 20, "IncrementalTint": 5, **whole}
    (inbox / "019.job").write_text(f"photo={raw}\nlook=yes\nexposure=0\n")
    plugin.work(always)
    assert dict(world.photos[raw].develop) == {"Exposure2012": 0, "WhiteBalance": "As Shot", **whole}

    # The loop shows it is alive, and ends when another run or Stop.lua takes the file over.
    names = []

    def on_sleep(count):
        names.append((inbox / "plugin.txt").read_text())
        if count == 20:
            plugin.stop()

    world.onSleep = on_sleep
    assert not (inbox / "presets.txt").exists()
    plugin.run()
    assert (inbox / "presets.txt").read_text() == "u-1\tStudio\tSoft skin\nu-2\tStudio\tPunch\n"
    assert not (inbox / "presets.wanted").exists()
    assert world.sleeps == 20 and len(set(names)) == 1
    assert (inbox / "plugin.txt").read_text() == "stopped"
    # The copy from the App Store keeps its notes next to Lightroom's own files, and says so in a file beside the plug-in.
    beside = home / "beside"
    shutil.copytree(PLUGIN, beside)
    (beside / "Place.lua").write_text("return 'Adobe/Lightroom/Clickstop'\n")
    lua = LuaRuntime(unpack_returned_tuples=True)
    other = lua.execute(STAND_IN, str(home), str(beside), Files)
    assert other.folder == str(home / "Library/Application Support/Adobe/Lightroom/Clickstop")
    assert plugin.folder == str(inbox)
    print("The Lightroom plug-in works with the stand-in.")
finally:
    shutil.rmtree(home)
