"""Trains the NPC brains by evolution in a fast simulated fight.
    python3 brain/train.py            (about a few minutes, writes brain/weights.json)
Nothing here says "run away when hurt": each personality only gets a score, and the behaviour evolves."""
import json
import sys
import numpy as np
from model import N_PARAMS, PERSONALITIES, WEIGHTS_FILE, unpack, forward

DT, STEPS = 0.1, 160

# what each personality is rewarded for
SCORE = {
    "brave": dict(dealt=4.0, taken=1.0, alive=0.002, death=0.8, far=-0.004, hands=0.004, safe=0.0),
    "coward": dict(dealt=0.8, taken=3.0, alive=0.012, death=3.0, far=0.003, hands=0.0, safe=0.014),
    "sly": dict(dealt=3.5, taken=2.5, alive=0.006, death=2.0, far=0.0, hands=0.003, safe=0.002),
}


def episode(theta, w, seed, record=None):
    """theta: (P, N_PARAMS). Returns score per individual, averaged over E fights."""
    rng = np.random.default_rng(seed)
    P, E = len(theta), 30
    layers = unpack(theta)
    z = lambda: np.zeros((P, E))
    u = lambda lo, hi: np.broadcast_to(rng.uniform(lo, hi, E), (P, E))
    pweap = np.broadcast_to(rng.integers(0, 3, E), (P, E))          # player: 0 bare, 1 blade, 2 gun
    nweap = np.broadcast_to(rng.integers(0, 3, E), (P, E))          # npc:    0 bare, 1 melee, 2 gun
    mercy = np.broadcast_to(rng.random(E) < 0.85, (P, E))            # does this player spare hands-up enemies
    aggro = u(0.3, 1.0)
    d = u(1.0, 9.0).copy()
    hp = np.ones((P, E)) * u(0.18, 1.0)
    php = np.ones((P, E)) * u(0.3, 1.0)
    arms, leg, pain, fear, anger, ally = z(), z(), z(), z(), z(), z()
    arms += np.broadcast_to(np.where(rng.random(E) < 0.1, 0.5, 0.0), (P, E))
    leg += np.broadcast_to(rng.random(E) < 0.08, (P, E))
    aim, swing, pcool, ncool, mem1, mem2, mood, score = z(), z(), z(), z(), z(), z(), z(), z()
    for step in range(STEPS):
        mood = 0.9 * mood + 0.1 * rng.normal(0, 2.0, E)
        obs = np.stack([np.minimum(d, 12) / 12, np.exp(-d / 1.5), aim, pweap == 2, pweap == 1, swing > 0,
                        hp, arms, leg, pain, fear, anger, ally, nweap == 2, nweap == 1,
                        np.clip(ncool, 0, 1), php, np.clip(mood, -1, 1), mem1, mem2], -1).astype(float)
        out = forward(layers, obs)
        alive = hp > 0
        move, side, attack, dodge, hands, panic, taunt = (out[..., i] for i in range(7))
        mem1, mem2 = out[..., 7], out[..., 8]
        surrender = (hands > 0.4) & alive
        ducking = (dodge > 0.3) & ~surrender
        running = (panic > 0.4) & ~surrender
        speed = np.where(leg > 0, 0.6, 2.6) * np.where(ducking, 0.55, 1.0) * np.where(running, 1.35, 1.0)
        move = np.where(running, -1.0, move)
        move = np.where(surrender, 0.0, move)
        side = np.where(surrender, 0.0, side)
        d = np.clip(d - move * speed * DT * alive, 0.6, 8.0)      # walls: you cannot run forever
        lateral = np.abs(side) * speed / 2.6

        # ---- the player
        spare = surrender & mercy
        noise = rng.random(E)
        want = np.where((pweap == 2) & (d < 11) & ~spare, 1.0, 0.0) * (np.sin(step * 0.11 + 7 * aggro) > -0.35)
        aim = np.clip(aim + (want - aim) * 0.22 + rng.normal(0, 0.05, E) * (pweap == 2), 0, 1)
        chase = np.where(running, 2.9, 1.0)
        pv = np.where(pweap == 1, -1.6 * aggro * chase, np.where(pweap == 0, -0.9 * aggro * chase, np.sin(step * 0.05 + 9 * aggro) * 0.8))
        d = np.clip(d + np.where(spare, 0.0, pv) * DT, 0.6, 8.0)
        pcool = np.maximum(pcool - DT, 0)
        start = (pweap != 2) & (d < 1.9) & (pcool <= 0) & ~spare & alive
        swing = np.where(start, 0.4, swing)
        pcool = np.where(start, 1.1 + 0.6 * (1 - aggro), pcool)
        landed = (swing > 0) & (swing <= DT * 1.01)
        swing = np.maximum(swing - DT, 0)
        reach = np.where(pweap == 1, 1.6, 1.15)
        p_hit = np.where(landed & (d < reach), np.clip(0.85 - 0.45 * ducking - 0.2 * lateral, 0.05, 1), 0.0)
        shoot = (pweap == 2) & (aim > 0.55) & (pcool <= 0) & alive & ~spare
        p_hit = np.where(shoot, np.clip(1.0 - d / 14, 0.2, 0.85) * (1 - 0.6 * lateral) * (1 - 0.45 * ducking), p_hit)
        pcool = np.where(shoot, 0.7, pcool)
        hit = (noise < p_hit) & alive
        dmg = np.where(hit, np.where(pweap == 0, 0.1, 0.22), 0.0)
        luck = rng.random(E)
        arms = np.minimum(1, arms + np.where(hit & (pweap > 0) & (luck < 0.16), 0.5, 0))
        leg = np.maximum(leg, np.where(hit & (pweap > 0) & (luck > 0.93), 1.0, 0.0))
        was = hp.copy()
        hp = hp - dmg
        died = (was > 0) & (hp <= 0)

        # ---- the npc hits back
        ncool = np.maximum(ncool - DT, 0)
        nreach = np.where(nweap == 2, 10.0, np.where(nweap == 1, 1.55, 1.1))
        can = (attack > 0.15) & (ncool <= 0) & alive & ~surrender & ~running & (arms < 1) & (d < nreach)
        chance = np.where(nweap == 2, np.clip(0.75 - d / 16, 0.1, 0.7) * (1 - 0.5 * lateral), 0.8)
        landed_n = can & (rng.random(E) < chance) & (php > 0)
        dealt = np.where(landed_n, np.where(nweap == 1, 0.17, np.where(nweap == 2, 0.11, 0.08)), 0.0)
        ncool = np.where(can, np.where(nweap == 2, 1.1, 0.8), ncool)
        php = php - dealt

        # ---- feelings (same formulas in scripts/brain.gd)
        ev = rng.random(E) < 0.004
        ally = np.where(ev, 1.0, ally * 0.97)
        pain = np.clip(pain * 0.86 + dmg * 2.5, 0, 1)
        fear = np.clip(fear * 0.975 + (dmg > 0) * 0.35 + shoot * 0.05 + ev * 0.45 + aim * 0.012, 0, 1)
        anger = np.clip(anger * 0.985 + (dmg > 0) * 0.3 + ev * 0.3, 0, 1)

        score += dealt * w["dealt"] - dmg * w["taken"] + alive * w["alive"] - died * w["death"]
        score += alive * w["far"] * np.minimum(d, 9) / 9
        # armed people who just give up are boring unless they are really beaten
        score -= surrender * ((nweap > 0) & (arms < 1) & (hp > 0.5)) * w["hands"] * 4
        score += (taunt > 0.5) * np.where((d > 2.5) & (hp > 0.6) & (anger > 0.2) & (aim < 0.3), 0.004, -0.004)
        score += surrender * spare * (hp < 0.55) * w["safe"]
        score -= (out[..., :7] ** 2).mean(-1) * 0.0022          # calm, shaded reactions beat all-or-nothing
        if record is not None:
            record.append((d.copy(), surrender.copy(), ducking.copy(), running.copy(), can.copy()))
    return score.mean(1)


def train(name, generations=220, pop=96, seed=0):
    rng = np.random.default_rng(seed)
    w = SCORE[name]
    mean = rng.normal(0, 0.3, N_PARAMS)
    m, v = np.zeros(N_PARAMS), np.zeros(N_PARAMS)
    sigma, lr = 0.12, 0.05
    for g in range(1, generations + 1):
        eps = rng.normal(0, 1, (pop // 2, N_PARAMS))
        theta = mean + sigma * np.concatenate([eps, -eps])
        f = episode(theta, w, seed * 100000 + g)
        ranks = np.empty(pop)
        ranks[np.argsort(f)] = np.linspace(-0.5, 0.5, pop)
        grad = (ranks[:pop // 2] - ranks[pop // 2:]) @ eps / (pop * sigma)
        m = 0.9 * m + 0.1 * grad
        v = 0.99 * v + 0.01 * grad ** 2
        mean += lr * (m / (1 - 0.9 ** g)) / (np.sqrt(v / (1 - 0.99 ** g)) + 1e-8) - lr * 0.01 * mean
        if g % 40 == 0 or g == 1:
            print(f"{name} gen {g}: score {f.mean():.3f} best {f.max():.3f}", flush=True)
    return mean


if __name__ == "__main__":
    gens = int(sys.argv[1]) if len(sys.argv) > 1 else 220
    brains = {}
    for i, name in enumerate(PERSONALITIES):
        brains[name] = [round(float(x), 4) for x in train(name, gens, seed=i + 1)]
    with open(WEIGHTS_FILE, "w") as fh:
        json.dump({"version": 1, "brains": brains}, fh, separators=(",", ":"))
    print("saved", WEIGHTS_FILE)
