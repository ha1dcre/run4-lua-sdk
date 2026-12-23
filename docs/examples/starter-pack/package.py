"""Export the RUN4 Lua starter pack and its individual import ZIPs."""
from argparse import ArgumentParser
from io import BytesIO
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

SOURCE = Path(__file__).resolve().parent
GUIDE = SOURCE.parents[1] / "run4-lua-api.md"
SCRIPTS = ("firstvoice", "midisteps", "macrovoice")


def write_file(archive, name, data):
    entry = ZipInfo(name)
    entry.external_attr = 0o100644 << 16
    archive.writestr(entry, data, compress_type=ZIP_DEFLATED)


def script_zip(name):
    source = SOURCE / name / f"{name}.lua"
    data = BytesIO()
    with ZipFile(data, "w") as archive:
        write_file(archive, f"{name}/{source.name}", source.read_bytes())
    return data.getvalue()


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("output_directory", type=Path)
    output = parser.parse_args().output_directory
    output.mkdir(parents=True, exist_ok=True)

    # The outer archive is a download for authors. RUN4 imports the inner ZIPs.
    with ZipFile(output / "RUN4-Lua-Starter-Pack.zip", "w") as bundle:
        readme = (SOURCE / "README.md").read_text(encoding="utf-8")
        write_file(bundle, "README.md",
                   readme.replace("../../run4-lua-api.md", "run4-lua-api.md").encode("utf-8"))
        guide = GUIDE.read_text(encoding="utf-8")
        write_file(bundle, "run4-lua-api.md",
                   guide.replace("examples/starter-pack/README.md", "README.md").encode("utf-8"))
        for name in SCRIPTS:
            data = script_zip(name)
            (output / f"{name}.zip").write_bytes(data)
            write_file(bundle, f"{name}.zip", data)
            write_file(bundle, f"{name}/{name}.lua",
                       (SOURCE / name / f"{name}.lua").read_bytes())


if __name__ == "__main__":
    main()
