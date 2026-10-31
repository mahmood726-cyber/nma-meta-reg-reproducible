#!/usr/bin/env python3
'''Convert captured PNGs to publication TIFFs and matching DOCX PNGs.'''

import json
import math
from pathlib import Path
import sys

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent


def local(value):
    result = Path(value).resolve()
    if not result.is_relative_to(ROOT):
        raise ValueError(f'Path outside project: {value}')
    return result


def require(condition, message):
    # Explicit checks remain active when Python is invoked with -O.
    if not condition:
        raise AssertionError(message)


def main(args):
    if len(args) != 1:
        raise ValueError('Usage: python figures/totiff.py <outDir>')
    out_dir = local(args[0])
    png_dir = local(out_dir / 'png')
    pngs = sorted(
        (p for p in png_dir.iterdir() if p.is_file() and p.suffix.lower() == '.png'),
        key=lambda p: p.name,
    )
    require(pngs, f'No PNG files in {png_dir}')
    require(len({p.stem.casefold() for p in pngs}) == len(pngs),
            'PNG names would overwrite the same output')
    tiff_dir = local(out_dir / 'tiff')
    docx_dir = local(out_dir / 'docx')
    tiff_dir.mkdir(parents=True, exist_ok=True)
    docx_dir.mkdir(parents=True, exist_ok=True)
    check_file = local(out_dir / 'tiff-check.json')
    # A failed rerun must not leave an old success report.
    check_file.unlink(missing_ok=True)
    for source in pngs:
        source = local(source)
        tiff_file = local(tiff_dir / (source.stem + '.tif'))
        docx_file = local(docx_dir / (source.stem + '.png'))
        with Image.open(source) as original:
            require(original.format == 'PNG', f'Not a PNG: {source}')
            rgba = original.convert('RGBA')
            try:
                rgb = Image.new('RGB', rgba.size, 'white')
                rgb.paste(rgba, mask=rgba.getchannel('A'))
            finally:
                rgba.close()
        try:
            if rgb.width > 3000:
                new_height = max(1, round(rgb.height * 3000 / rgb.width))
                resized = rgb.resize((3000, new_height), Image.Resampling.LANCZOS)
                rgb.close()
                rgb = resized
            rgb.save(tiff_file, format='TIFF', compression='tiff_lzw', dpi=(300, 300))
            rgb.save(docx_file, format='PNG', dpi=(300, 300))
        finally:
            rgb.close()
        print(f'Written: {tiff_file.relative_to(ROOT)}')
        print(f'Written: {docx_file.relative_to(ROOT)}')

    checks = []
    print('name\twidth\theight\tdpi\tcompression\tmode')
    # Reopen every TIFF in the output directory, including any pre-existing TIFFs.
    tiffs = sorted(
        (p for p in tiff_dir.iterdir()
         if p.is_file() and p.suffix.lower() in {'.tif', '.tiff'}),
        key=lambda p: p.name,
    )
    require(tiffs, 'No TIFF files to verify')
    for file in tiffs:
        with Image.open(local(file)) as reopened:
            reopened.load()
            dpi = reopened.info.get('dpi')
            compression = reopened.info.get('compression')
            require(reopened.format == 'TIFF', f'{file.name}: not TIFF')
            require(reopened.mode == 'RGB', f'{file.name}: mode is {reopened.mode}')
            require(compression == 'tiff_lzw', f'{file.name}: compression is {compression}')
            require(dpi is not None and len(dpi) == 2
                    and all(math.isfinite(float(d)) and float(d) >= 300 for d in dpi),
                    f'{file.name}: invalid DPI {dpi}')
            check = {
                'name': file.name, 'width': reopened.width, 'height': reopened.height,
                'dpi': [float(d) for d in dpi], 'compression': compression,
                'mode': reopened.mode,
            }
            checks.append(check)
            print(f'{file.name}\t{reopened.width}\t{reopened.height}\t'
                  f'{float(dpi[0]):g}x{float(dpi[1]):g}\t{compression}\t{reopened.mode}')
    check_file.write_text(json.dumps(checks, indent=2, allow_nan=False) + '\n', encoding='utf-8')
    print(f'Written: {check_file.relative_to(ROOT)}')


if __name__ == '__main__':
    try:
        main(sys.argv[1:])
    except Exception as error:
        print(f'FAIL: {error}', file=sys.stderr)
        sys.exit(1)
