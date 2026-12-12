"""Second opinions on a target's find, asked straight of a different model than the one that made the prediction.

Every model gets the same evidence packet: pictures drawn from the case (the light curve around each revealed window,
or the seasons of a blink with their rings), the measurements, and what the catalogues and checks found. It never
sees another model's opinion. The question is versioned, and each opinion is kept with the provider, the model, the
question's version and the observations the model says it relied on. Asking goes straight to official provider APIs
(OpenAI, Anthropic) or an explicitly configured local vision server in review.py.
"""

from __future__ import annotations

import base64
import datetime as dt
import inspect
import io
import json

from PIL import Image, ImageDraw

from . import case, review, spend
from .project import Project, commit

QUESTION_VERSION = "sky-opinion-1"
QUESTION = (
    "You are giving an independent second opinion on a possible find in public telescope data. You did not make the "
    "prediction and you are not told anyone else's opinion. Judge only from the pictures and measurements below. "
    "Code made every measurement; do not recompute them. Two reductions of one TESS sector are one observation of the sky. "
    "First say in a few words what the data show, then whether they support a real astrophysical event on the target that "
    "is worth a closer look. Reply with JSON only: "
    '{"what_it_shows": "a few words", "agrees": true or false, "note": "one sentence", "cited": ["observation IDs you relied on"]}.'
)

NIGHT, PANEL, CREAM, CYAN, AMBER, GREEN, DIM = (17, 24, 41), (27, 36, 57), (243, 233, 210), (143, 211, 255), (242, 163, 58), (114, 214, 160), (125, 135, 158)


def _png(img: Image.Image) -> str:
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return "data:image/png;base64," + base64.b64encode(buf.getvalue()).decode()


def light_curve_picture(drawn: list[dict], duration_hours: float) -> Image.Image:
    """One revealed window as a picture: each reduction's points against the hours from the predicted centre, the
    window shaded. Cyan is SPOC, cream is QLP."""
    w, h, pad = 900, 360, 40
    img = Image.new("RGB", (w, h), NIGHT)
    g = ImageDraw.Draw(img)
    g.rectangle([pad, pad, w - pad, h - pad], fill=PANEL)
    points = [(x, y, d.get("reduction")) for d in drawn for x, y in d.get("points", [])]
    span_h = 15
    top = max([abs(y) for _, y, _ in points] + [1])
    sx = lambda x: pad + (x + span_h) / (2 * span_h) * (w - 2 * pad)
    sy = lambda y: h / 2 - y / top * (h / 2 - pad)
    g.rectangle([sx(-duration_hours / 2), pad, sx(duration_hours / 2), h - pad], fill=(60, 50, 40))
    g.line([pad, h / 2, w - pad, h / 2], fill=DIM)
    for x, y, reduction in points:
        if abs(x) <= span_h:
            g.ellipse([sx(x) - 2, sy(y) - 2, sx(x) + 2, sy(y) + 2], fill=CYAN if reduction == "SPOC" else CREAM)
    sector = drawn[0].get("sector") if drawn else "?"
    g.text((pad, 10), f"TESS sector {sector}: brightness change (ppt, top {top:.1f}) against hours from the predicted centre (±{span_h}). "
                      f"Shaded: the predicted {duration_hours:.2f}-hour window. Cyan SPOC, cream QLP.", fill=CREAM)
    return img


def blink_picture(root, pid: str, seasons: list[int], predicted: list, found: list, shape: list[int]) -> Image.Image:
    """The seasons of a blink side by side, oldest first, with the predicted (amber) and found (green) rings on the last."""
    frames = [Image.open(root / "case" / "blink" / pid / f"season-{s:02d}.png").convert("RGB").resize((shape[1] * 3, shape[0] * 3))
              for s in seasons]
    w, h = frames[0].size
    img = Image.new("RGB", (w * len(frames) + 10 * (len(frames) - 1), h + 30), NIGHT)
    for i, f in enumerate(frames):
        img.paste(f, (i * (w + 10), 30))
    g = ImageDraw.Draw(img)
    x0 = (len(frames) - 1) * (w + 10)
    for xy, colour in [(xy, AMBER) for xy in predicted] + [(xy, GREEN) for xy in found if xy]:
        cx, cy = x0 + (xy[0] + 0.5) * 3, 30 + (shape[0] - 0.5 - xy[1]) * 3
        g.ellipse([cx - 10, cy - 10, cx + 10, cy + 10], outline=colour, width=2)
    g.text((4, 8), "NEOWISE W2 seasons, oldest first, north up, east left, 1.375 arcsec per pixel. Last: held back until the reveal. "
                   "Amber ring: predicted from the earlier seasons. Green ring: the nearest point found.", fill=CREAM)
    return img


def evidence(p: Project) -> tuple[list[str], str, list[str]]:
    """The pictures, the question with the measurements and checks, and the observation IDs shown. The same for every
    model asked."""
    t = case.target(p) or {}
    lines = [QUESTION, "", f"Target: {t.get('name')} at RA {t.get('ra_deg')}, Dec {t.get('dec_deg')} (ICRS, J2000)."]
    images, shown = [], []
    for saved in case.predictions(p):
        reveal = next((r for r in case.reveals(p) if r["prediction"] == saved["id"]), None)
        if not reveal:
            continue
        lines.append(f"Prediction {saved['id']} ({saved['kind']}), saved before its observations were opened. Basis: "
                     + json.dumps({k: v for k, v in saved['basis'].items() if k not in ('training_observations',)}, default=str)[:600])
        for w in reveal.get("windows", []):
            lines.append("  Window: " + json.dumps({k: v for k, v in w.items()}, default=str))
        for r in reveal["results"]:
            shown.append(r["observation_id"])
            lines.append("  Measured in " + r["observation_id"] + ": " + json.dumps({k: v for k, v in r.items() if k not in ("observation_id", "method", "recorded")}, default=str))
        if saved["kind"] == "transit_windows":
            folder = p.path("case", "windows", saved["id"])
            by_center: dict[float, list[dict]] = {}
            for f in sorted(folder.glob("*.json")):
                d = json.loads(f.read_text())
                by_center.setdefault(d["center"], []).append(d)
            for center in sorted(by_center):
                images.append(_png(light_curve_picture(by_center[center], saved["basis"]["duration_hours"])))
        elif saved["kind"] == "motion_track":
            b = saved["basis"]
            images.append(_png(blink_picture(p.root, saved["id"], b["training_seasons"] + [b["held_back_season"]],
                                             [w["predicted_xy"] for w in saved["windows"]],
                                             [r.get("found_xy") for r in reveal["results"]], b["grid"]["shape"])))
    for c in case.checks(p):
        lines.append(f"  Check {c['check']} ({c.get('about', '')}): {c['status']}: {c['words']} [{c['source']}]")
    return images, "\n".join(lines), sorted(set(shown))


def ask_raw(model: str, images: list[str], question: str, project: Project | None = None) -> str:
    """The model's reply text, asked straight through official OpenAI, Anthropic, or local vision APIs."""
    return review.ask_raw(model, images, question, project=project)


def not_allowed(p: Project, name: str, model: str) -> str:
    """Check both the display name and the provider's model ID."""
    identity = {name.strip().casefold(), model.strip().casefold()}
    if "" in identity:
        return "A second opinion needs a model ID and name."
    if any(s.get("saved_by", "").strip().casefold() in identity for s in case.predictions(p)):
        return f"{name} made the prediction, so its opinion would not be a second one"
    for previous in case.opinions(p):
        if any(previous.get(key, "").strip().casefold() in identity for key in ("model", "model_id")):
            return f"{name} has already given its opinion on this find"
    return ""


def _reply(text: str) -> dict:
    value = json.loads(text[text.find("{"): text.rfind("}") + 1])
    if (not isinstance(value, dict) or type(value.get("agrees")) is not bool
            or not isinstance(value.get("what_it_shows"), str) or not value["what_it_shows"].strip()
            or not isinstance(value.get("note"), str) or not isinstance(value.get("cited"), list)
            or not all(isinstance(c, str) for c in value["cited"])):
        raise ValueError("The model returned an incomplete or invalid second opinion.")
    return value


def second_opinion(project: str, models: list[tuple[str, str]]) -> dict:
    """Ask down a list of (model id, name) until a model that is allowed answers, and keep its opinion. A model that
    fails is recorded as tried, which does not count as an opinion."""
    p = Project(project).check()
    if not case.reveals(p):
        raise ValueError("Nothing has been revealed yet, so there is nothing for a second model to judge.")
    images, question, shown = evidence(p)
    tried = []
    for model, name in models:
        why = not_allowed(p, name, model)
        if why:
            tried.append({"model": name, "reason": why})
            continue
        try:
            if "project" in inspect.signature(ask_raw).parameters:
                text = ask_raw(model, images, question, project=p)
            else:
                text = ask_raw(model, images, question)
            v = _reply(text)
        except spend.SpendCapReached as exc:
            tried.append({"model": name, "reason": str(exc)[:200]})
            break
        except Exception as exc:
            tried.append({"model": name, "reason": str(exc)[:200]})
            continue
        opinion = {"model": name, "model_id": model, "provider": review.provider_name(model),
                   "question_version": QUESTION_VERSION, "agrees": v["agrees"], "summary": v["what_it_shows"][:200],
                   "note": v["note"][:300], "cited": [c for c in v["cited"] if c in shown], "shown": shown,
                   "asked": dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat()}
        with p.locked("case-opinions"):
            # A concurrent request may have finished while this model was answering.
            if why := not_allowed(p, name, model):
                tried.append({"model": name, "reason": why})
                continue
            listed = case.opinions(p)
            listed.append(opinion)
            case._write(p.path("case", "opinions.json"), listed)
        from . import verify
        verify.refresh_gates(p)
        case.save_reasons(p)
        commit(p.root, f"Second opinion from {name}: {'agrees' if opinion['agrees'] else 'does not agree'}")
        return {"opinion": opinion, "tried": tried, "spend": spend.summary(p)}
    with p.locked("case-opinions"):
        failed = case._read(p.path("case", "opinions-tried.json"), [])
        failed.extend({**t, "asked": dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat()} for t in tried)
        case._write(p.path("case", "opinions-tried.json"), failed)
    return {"opinion": None, "tried": tried, "spend": spend.summary(p)}
