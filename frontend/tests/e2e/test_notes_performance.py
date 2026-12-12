import json
import platform
import random
import statistics
import time
from datetime import UTC, datetime
from pathlib import Path
from urllib.parse import urlsplit

import pytest
from playwright.sync_api import APIRequestContext, Page

FOLDER = "perf-baseline"
TARGETS_MS = {"open": 500, "save": 750}


class _Headers(dict):
    """Headers de escrita; o repr oculta o token antiforgery em tracebacks do pytest."""

    def __repr__(self) -> str:
        return "{<headers de escrita ocultos>}"


def _content(index: int, revision: int) -> str:
    body = "\n".join(
        f"- Item {line} da nota {index}: texto representativo de uma nota de trabalho em Markdown."
        for line in range(1, 31)
    )
    return (
        f"# Nota de referência {index:05d}\n\n"
        "Vault sintético do baseline de desempenho; não contém dados reais.\n\n"
        f"## Lista\n\n{body}\n\n"
        f"## Código\n\n```text\nexemplo {index}\n```\n\n"
        f"Revisão {revision}.\n"
    )


def _timed(action) -> tuple[float, object]:
    started = time.perf_counter()
    response = action()
    return (time.perf_counter() - started) * 1000, response


def _summary(samples: list[float]) -> dict[str, float | int]:
    ordered = sorted(samples)
    percentiles = statistics.quantiles(ordered, n=100, method="inclusive")
    return {
        "count": len(ordered),
        "p50": round(statistics.median(ordered), 1),
        "p95": round(percentiles[94], 1),
        "p99": round(percentiles[98], 1),
        "max": round(ordered[-1], 1),
    }


def _seed(request: APIRequestContext, notes_url: str, headers: dict[str, str], count: int) -> int:
    catalog = request.get(notes_url)
    assert catalog.status == 200
    existing = {item["path"] for item in catalog.json()}
    created = 0
    for index in range(count):
        path = f"{FOLDER}/nota-{index:05d}.md"
        if path in existing:
            continue
        response = request.post(f"{notes_url}/{path}", headers=headers, data={"content": _content(index, 0)})
        assert response.status in (201, 409), f"criação de {path} retornou {response.status}"
        created += 1
    return created


@pytest.mark.e2e
@pytest.mark.performance
def test_notes_performance_baseline(
    authenticated_page: Page,
    base_url: str,
    pytestconfig: pytest.Config,
) -> None:
    if not pytestconfig.getoption("performance_baseline"):
        pytest.skip("Baseline de desempenho é opt-in: use --performance-baseline.")
    vault_id = pytestconfig.getoption("write_vault_id")
    if not vault_id:
        pytest.skip("Defina --write-vault-id ou ALTIVY_E2E_WRITE_VAULT_ID para usar um vault isolado.")
    note_count = pytestconfig.getoption("performance_notes")
    sample_count = pytestconfig.getoption("performance_samples")

    request = authenticated_page.request
    antiforgery = request.get(f"{base_url}/bff/antiforgery")
    assert antiforgery.status == 200
    origin = "{0.scheme}://{0.netloc}".format(urlsplit(base_url))
    write_headers = _Headers({"Origin": origin, "X-Altivy-Antiforgery": antiforgery.json()["requestToken"]})
    notes_url = f"{base_url}/api/v1/vaults/{vault_id}/notes"
    entries_url = f"{base_url}/api/v1/vaults/{vault_id}/entries"
    created = _seed(request, notes_url, write_headers, note_count)

    rng = random.Random(20261124)
    samples: dict[str, list[float]] = {"open": [], "save": [], "list_catalog": [], "list_folder": []}
    warmup = 10
    for iteration in range(warmup + sample_count):
        index = rng.randrange(note_count)
        note_url = f"{notes_url}/{FOLDER}/nota-{index:05d}.md"
        opened_ms, opened = _timed(lambda: request.get(note_url))
        assert opened.status == 200
        saved_ms, saved = _timed(
            lambda: request.put(
                note_url,
                headers=_Headers({**write_headers, "If-Match": opened.headers["etag"]}),
                data={"content": _content(index, iteration + 1)},
            )
        )
        assert saved.status == 204, f"PUT retornou {saved.status}"
        if iteration < warmup:
            continue
        samples["open"].append(opened_ms)
        samples["save"].append(saved_ms)
        if iteration % 4 == 0:
            catalog_ms, catalog = _timed(lambda: request.get(notes_url))
            assert catalog.status == 200
            folder_ms, folder = _timed(lambda: request.get(entries_url, params={"parentPath": FOLDER}))
            assert folder.status == 200
            samples["list_catalog"].append(catalog_ms)
            samples["list_folder"].append(folder_ms)

    results = {name: _summary(values) for name, values in samples.items()}
    report = {
        "measuredAtUtc": datetime.now(UTC).isoformat(timespec="seconds"),
        "baseUrl": base_url,
        "vaultId": vault_id,
        "notes": note_count,
        "notesCreatedForRun": created,
        "noteBytes": len(_content(0, 0).encode()),
        "samples": sample_count,
        "warmup": warmup,
        "client": f"Playwright APIRequestContext (sequencial, 1 usuário), {platform.machine()}",
        "targetsP95Ms": TARGETS_MS,
        "results": results,
    }
    destination = Path(pytestconfig.getoption("performance_report"))
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps(results, indent=2))

    for operation, target in TARGETS_MS.items():
        assert results[operation]["p95"] <= target, f"{operation}: p95 {results[operation]['p95']} ms > {target} ms"
