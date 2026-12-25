import struct, hashlib, os, sys
os.chdir(os.path.dirname(os.path.abspath(__file__)))
# initramfs cpio.gz via python newc
import gzip
root="initramfs-stage2"
entries=[]
for dirpath,dirnames,filenames in os.walk(root):
    for name in sorted(dirnames+filenames):
        p=os.path.join(dirpath,name)
        rel=os.path.relpath(p,root)
        entries.append((rel,p))
entries.sort()
out=bytearray(); ino=1
def pad4(b):
    while len(b)%4: b.append(0)
for rel,p in entries:
    st=os.lstat(p)
    if os.path.islink(p):
        data=os.readlink(p).encode(); mode=0o120777
    elif os.path.isdir(p):
        data=b""; mode=0o40755
    else:
        data=open(p,"rb").read(); mode=0o100755 if os.access(p,os.X_OK) else 0o100644
    name=rel.encode()+b"\x00"
    hdr=("070701%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x" % (
        ino,mode,0,0,1,0,len(data),0,0,0,0,len(name),0)).encode()
    out+=hdr+name; pad4(out); out+=data; pad4(out); ino+=1
name=b"TRAILER!!!\x00"
hdr=("070701%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x" % (ino,0,0,0,1,0,0,0,0,0,0,len(name),0)).encode()
out+=hdr+name; pad4(out)
ramdisk=gzip.compress(bytes(out),6)
open("initramfs-stage2.cpio.gz","wb").write(ramdisk)
kernel=open("../stage1/Image.gz-dtb-v5","rb").read()
dtb=open("../stage1/sdm712-xiaomi-grus-v5.dtb","rb").read()
cmdline=b"console=tty0 console=ttyMSM0,115200n8 earlycon=msm_geni_serial,0xa90000 root=/dev/ram0 rw init=/init loglevel=7 consoleblank=0 panic=30"
page=4096
def align(n): return (n+page-1)//page*page
sha=hashlib.sha1()
for part in (kernel,ramdisk,b"",b"",dtb):
    sha.update(part); sha.update(struct.pack("<I",len(part)))
boot_id=sha.digest()+b"\x00"*12
header=struct.pack("<8s10I16s512s32s1024sIQIIQ",
    b"ANDROID!",len(kernel),0x8000,len(ramdisk),0x1000000,0,0,0x100,page,2,469762441,
    b"",cmdline,boot_id,b"",0,0,1660,len(dtb),0x1f00000)
assert len(header)==1660, len(header)
img=bytearray(header); img+=b"\x00"*(page-len(img))
img+=kernel; img+=b"\x00"*(align(len(kernel))-len(kernel))
img+=ramdisk; img+=b"\x00"*(align(len(ramdisk))-len(ramdisk))
img+=dtb; img+=b"\x00"*(align(len(dtb))-len(dtb))
open("boot-stage2.img","wb").write(img)
print("boot-stage2.img",len(img),hashlib.sha256(img).hexdigest())
print("ramdisk",len(ramdisk),"kernel",len(kernel),"dtb",len(dtb))
