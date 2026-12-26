import sys, os, glob
from PIL import Image
from PIL.TiffImagePlugin import IFDRational as R
fs, ocv, out = sys.argv[1:]
def put(files, folder, exposures, start, size=None):
    os.makedirs(folder)
    for i, (f, t) in enumerate(zip(files, exposures)):
        im = Image.open(f).convert("RGB"); im = im.resize(size, 3) if size else im; e = Image.Exif(); e[271] = "Canon"; e[272] = "Canon EOS R5"; e[274] = 1
        x = e.get_ifd(0x8769); s = start + 2 * i; when = f"2026:12.26 10:{s//60:02}:{s%60:02}".replace(".", ":")
        x[36867] = when; x[33434] = R(round(t * 10000), 10000); x[33437] = R(8, 1); x[34855] = 100; x[37386] = R(100, 1)
        im.save(f"{folder}/2026.12.26_Board_{100+start+i:04}.jpg", quality=92, exif=e)
p = sorted(glob.glob(fs + "/examples/pcb/pcb_0*.jpg"))
put(p, out + "/stack/2026.12.26 Board/Stack 01", [0.02] * 9, 0)
put(p[::3], out + "/gaps/2026.12.26 Board/Stack 01", [0.02] * 9, 0)
b = ocv + "/testdata/cv/hdr/exposures/bug_18180/"
put([b + f"{i}.jpg" for i in (2, 1, 3, 4)], out + "/night/2026.12.26 Courthouse", [0.5, 4.0, 1/15, 1/125], 0)
put(p + p[::-1], out + "/big/2026.12.26 Board/Stack 01", [0.02] * 20, 0, (8192, 5464))
