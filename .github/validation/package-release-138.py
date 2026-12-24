"""Package exact verified JPEG frames into the unsigned 1.3.8 release base."""
from pathlib import Path, PurePosixPath
import copy, hashlib, plistlib, struct, sys, zipfile

PACKS = (
    ("Fogata", "ee44e673de0178170f6ef98653fa2d6193f554f240e41f89a9fea88b0c8568bd", 122),
    ("Ronin", "8017f2d5e0d528cee83d8b6e2138836b0cf07260fcf52fb4bf9afe20c715bfa5", 400),
    ("I_C_U", "51ab9ba74dc69fc609a988eb938a6e849e8b43bdfdea05cc5dcbcd110631530e", 400),
)
APP = "Payload/IPAWatch.app/"
NOTICE = "Theme artwork: Fogata, Ronin and I_C_U; original gallery packages from TendieMaker Pack 4.\nhttps://github.com/mikevillarroel/tendiemaker/releases/tag/tendies-pack-v4\n\nTendieMaker repository software license:\nMIT License\n\nCopyright (c) 2026 Miguel Villarroel\n\nPermission is hereby granted, free of charge, to any person obtaining a copy\nof this software and associated documentation files (the \"Software\"), to deal\nin the Software without restriction, including without limitation the rights\nto use, copy, modify, merge, publish, distribute, sublicense, and/or sell\ncopies of the Software, and to permit persons to whom the Software is\nfurnished to do so, subject to the following conditions:\n\nThe above copyright notice and this permission notice shall be included in all\ncopies or substantial portions of the Software.\n\nTHE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR\nIMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,\nFITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE\nAUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER\nLIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,\nOUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE\nSOFTWARE.\n"
def sha(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()

def jpeg_dimensions(data):
    assert data[:2]==b"\xff\xd8" and data[-2:]==b"\xff\xd9"
    pos=2
    while pos < len(data):
        assert data[pos]==0xff
        while data[pos]==0xff: pos+=1
        marker=data[pos]; pos+=1
        if marker in (0xd8,0xd9) or 0xd0<=marker<=0xd7: continue
        size=struct.unpack_from(">H",data,pos)[0]
        assert size>=2 and pos+size<=len(data)
        if marker in (0xc0,0xc1,0xc2,0xc3,0xc5,0xc6,0xc7,0xc9,0xca,0xcb,0xcd,0xce,0xcf):
            height,width=struct.unpack_from(">HH",data,pos+3)
            return width,height
        pos+=size
    raise ValueError("Missing JPEG dimensions")

def validate(z):
    names=z.namelist()
    assert len(names)==len(set(names)) and z.testzip() is None
    assert not any(n.lower().endswith((".mobileprovision",".p12",".pfx",".key",".tendies",".tendie")) or n.startswith(APP+"_CodeSignature/") or n.endswith("automatic-install-public-chain.json") for n in names)
    p=plistlib.loads(z.read(APP+"Info.plist"))
    assert p["CFBundleIdentifier"]=="org.ipawatch.app"
    assert str(p["CFBundleVersion"])=="1" and p["CFBundleShortVersionString"]=="1.3.8"
    b=z.read(APP+"IPAWatch")
    magic,cpu,_,_,count,sz,_,_=struct.unpack_from("<8I",b)
    assert magic==0xfeedfacf and cpu==0x100000c
    offset=32
    for _ in range(count):
        c,l=struct.unpack_from("<II",b,offset)
        assert c!=0x1d and l>=8
        offset+=l
    assert offset==32+sz
    for marker in ("ipa-watch-prefer-paired-install","ipa-watch-signing-advanced","ipa-watch-paired-dns-help","BundledOriginalTendies",*(x[1] for x in PACKS)):
        assert marker.encode() in b,marker
    for lang in ("en","ar","es","fr","de","ja","ko","hi","ur"):
        d=plistlib.loads(z.read(APP+lang+".lproj/Localizable.strings"))
        assert d["theme-icu"]=="I_C_U" and "theme-neon-orbit" not in d
        assert d["notification-update-available-format"].count("%@")==1
        for f in ("signing","scan","discover","appearance"):
            for k in ("title","detail"): assert d["whats-new-beta-"+f+"-"+k]
        for k in ("personal-ai-toggle","local-sign-expanded-limit","local-sign-insufficient-space","local-paired-active-method","local-paired-optional-guide","local-paired-pair-first","local-paired-dns-guide","local-paired-open-settings"): assert d[k]
    return hashlib.sha256(b).hexdigest()

def package(base, packs, out):
    with zipfile.ZipFile(base) as b:
        binary=validate(b)
        assert not any("/BundledOriginalTendies/" in n for n in b.namelist())
        new={}
        with zipfile.ZipFile(out,"w") as o:
            for entry in b.infolist(): o.writestr(copy.copy(entry),b.read(entry))
            for name,digest,count in PACKS:
                p=packs/(name+".tendies")
                assert sha(p)==digest,(name,"pack digest")
                src=(f"descriptors/{name}/versions/1/contents/{name}-1170w-2532h@3x~iphone.wallpaper/"
                     f"{name}_Background-1170w-2532h@3x~iphone.ca/assets/")
                dst=APP+"BundledOriginalTendies/"+name+"-"+digest[:16]+"/"
                with zipfile.ZipFile(p) as a:
                    assert len(a.namelist())==len(set(a.namelist()))
                    for i in range(count):
                        info=a.getinfo(src+str(i)+".jpg")
                        assert 0<info.file_size<2*1024*1024
                        data=a.read(info)
                        assert jpeg_dimensions(data)==(584,1264)
                        key=dst+str(i)+".jpg"
                        o.writestr(key,data,compress_type=zipfile.ZIP_STORED)
                        new[key]=hashlib.sha256(data).hexdigest()
                key=dst+"verified.sha256"; data=digest.encode()
                o.writestr(key,data); new[key]=hashlib.sha256(data).hexdigest()
            key=APP+"TendieMaker-NOTICES.txt"; data=NOTICE.encode()
            o.writestr(key,data,compress_type=zipfile.ZIP_DEFLATED); new[key]=hashlib.sha256(data).hexdigest()
        with zipfile.ZipFile(out) as o:
            assert validate(o)==binary and len(new)==926
            assert o.namelist()==b.namelist()+list(new)
            for n in b.namelist(): assert b.read(n)==o.read(n),n
            for n,d in new.items(): assert hashlib.sha256(o.read(n)).hexdigest()==d,n
    print("Verified 922 original JPEG frames, 9 locales, all base entries unchanged, no signing material.")
    print("Public IPA size",out.stat().st_size,"SHA256",sha(out))

if __name__=="__main__":
    package(*map(Path,sys.argv[1:]))
