# Partition map for the SM-M356B (s5e8835) re-signed BL set.
# sector = PIT block_start * 8 (PIT fields are 4096-byte units, the block layer
# offset is in 512-byte sectors); lun comes from the PIT.
SPEC = [
    ("fld.bin",        0x0,     1),
    ("sboot.bin",      0x14000, 0),
    ("up_param.bin",   0x1C000, 0),
    ("keystorage.bin", 0x20000, 0),
    ("harx.bin",       0x3C400, 0),
    ("dtp.bin",        0x3DC00, 0),
    ("uh.bin",         0x3F400, 0),
    ("vbmeta.img",     0xFD480, 0),
    ("ldfw.img",       0x0,     4),
    ("tzsw.img",       0x4000,  4),
    ("tzar.img",       0x5000,  4),
    ("ssp.img",        0x8000,  4),
]
