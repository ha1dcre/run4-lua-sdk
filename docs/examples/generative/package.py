"""Export the generative scripts as RUN4 import ZIPs, plus one ZIP with all of them."""
from argparse import ArgumentParser
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

SOURCE = Path(__file__).resolve().parent
SCRIPTS = ("longtide", "shadow", "gravity", "pendula", "interlock", "sticks", "spin", "afterglow", "turing", "conductor", "patch", "follow")


def write_file(archive, name, data):
    entry = ZipInfo(name)
    entry.external_attr = 0o100644 << 16
    archive.writestr(entry, data, compress_type=ZIP_DEFLATED)


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("output_directory", type=Path)
    output = parser.parse_args().output_directory
    output.mkdir(parents=True, exist_ok=True)
    with ZipFile(output / "RUN4-Generative-Scripts.zip", "w") as bundle:
        write_file(bundle, "README.md", (SOURCE / "README.md").read_bytes())
        for name in SCRIPTS:
            path = output / f"{name}.zip"
            with ZipFile(path, "w") as archive:
                write_file(archive, f"{name}/{name}.lua", (SOURCE / name / f"{name}.lua").read_bytes())
            write_file(bundle, path.name, path.read_bytes())
            write_file(bundle, f"{name}/{name}.lua", (SOURCE / name / f"{name}.lua").read_bytes())


if __name__ == "__main__":
    main()
