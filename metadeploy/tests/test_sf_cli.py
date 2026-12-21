"""Checks on the Salesforce CLI that CumulusCI shells out to during plan installs.

CumulusCI runs `sf project convert source` before deploying any source-format
folder (a folder without package.xml), and for DxConvertFrom steps. Without a
working `sf` on PATH those plan steps fail at install time, which the rest of
the suite cannot see because it mocks CumulusCI at the org boundary.
"""
import json
import logging
import re
import shutil
import subprocess
from pathlib import Path

from cumulusci.core.sfdx import convert_sfdx_source

REPO_ROOT = Path(__file__).resolve().parents[2]

# Node 26 releases before 26.15.1 are affected by CVE-2026-143945.
MIN_PATCHED_NODE = (26, 15, 1)

VERSION_PATTERN = re.compile(r"@salesforce/cli/(\S+) \S+ node-v(\d+)\.(\d+)\.(\d+)")


def _sf_version():
    result = subprocess.run(
        ["sf", "--version"], capture_output=True, text=True, check=True, timeout=120
    )
    match = VERSION_PATTERN.search(result.stdout)
    assert match, f"unexpected `sf --version` output: {result.stdout!r}"
    cli_version, *node_parts = match.groups()
    return cli_version, tuple(int(part) for part in node_parts)


def test_sf_cli__on_path():
    assert shutil.which("sf"), "the Salesforce CLI (sf) is not on PATH"


def test_sf_cli__matches_pin():
    pinned = json.loads((REPO_ROOT / "sfcli" / "package.json").read_text())[
        "dependencies"
    ]["@salesforce/cli"]
    cli_version, _ = _sf_version()
    assert cli_version == pinned


def test_sf_cli__runs_on_patched_node():
    _, node_version = _sf_version()
    assert node_version >= MIN_PATCHED_NODE


def test_sf_cli__cumulusci_converts_source_format(tmp_path, monkeypatch):
    project = tmp_path / "project"
    classes = project / "force-app" / "main" / "default" / "classes"
    classes.mkdir(parents=True)
    (project / "sfdx-project.json").write_text(
        json.dumps(
            {
                "packageDirectories": [{"path": "force-app", "default": True}],
                "sourceApiVersion": "62.0",
            }
        )
    )
    (classes / "Greeter.cls").write_text("public class Greeter {}\n")
    (classes / "Greeter.cls-meta.xml").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<ApexClass xmlns="http://soap.sforce.com/2006/04/metadata">'
        "<apiVersion>62.0</apiVersion><status>Active</status></ApexClass>\n"
    )
    # CumulusCI runs the conversion from the product repo's root.
    monkeypatch.chdir(project)

    with convert_sfdx_source(
        project / "force-app", None, logging.getLogger(__name__)
    ) as mdapi_path:
        mdapi = Path(mdapi_path)
        package_xml = (mdapi / "package.xml").read_text()
        converted_class = (mdapi / "classes" / "Greeter.cls").read_text()

    assert "<members>Greeter</members>" in package_xml
    assert "<name>ApexClass</name>" in package_xml
    assert converted_class == "public class Greeter {}\n"
