#!/usr/bin/env python3
"""Convert between an OS-9 disk image and the CF card of the EC-6809.

The card works in 16-bit mode and the I/O board uses only D0-D7. One LBA of
512 bytes is 256 words: it holds one 256-byte sector in the low bytes, which
are the even bytes when the card is read on a PC. Sector N is LBA N.

    python3 cfimage.py disk.dsk card.cf         disk image to card image
    sudo dd if=card.cf of=/dev/sdX bs=512 conv=fsync

    sudo dd if=/dev/sdX of=card.cf bs=512 count=65536
    python3 cfimage.py -r card.cf disk.dsk      card image to disk image

The image starts at LBA 0: the card holds only this disk.
"""
import argparse
from pathlib import Path

SECTOR = 256
MAX_SECTORS = 1 << 24


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('-r', '--reverse', action='store_true',
                        help='card image to disk image')
    parser.add_argument('source', type=Path)
    parser.add_argument('target', type=Path)
    args = parser.parse_args()

    data = args.source.read_bytes()
    if args.reverse:
        if len(data) % (2 * SECTOR):
            raise SystemExit(f'{args.source}: not a whole number of 512-byte blocks')
        out = data[::2]
    else:
        data += bytes(-len(data) % SECTOR)
        if len(data) // SECTOR > MAX_SECTORS:
            raise SystemExit(f'{args.source}: more than {MAX_SECTORS} sectors')
        out = bytearray(2 * len(data))
        out[::2] = data
    args.target.write_bytes(out)
    print(f'{args.target}: {len(out)} bytes, '
          f'{min(len(data), len(out)) // SECTOR} sectors')


if __name__ == '__main__':
    main()
