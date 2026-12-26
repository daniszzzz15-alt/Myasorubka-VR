"""The NPC brain: a small neural network. The game runs the very same maths (scripts/brain.gd).

Inputs (20)                                Outputs (9), all in -1..1
 0 distance to player      10 fear          0 move towards (+) / away (-)
 1 player is very close    11 anger         1 strafe left / right
 2 player aims at me       12 saw ally die  2 attack
 3 player holds a gun      13 I have a gun  3 dodge / duck
 4 player holds a blade    14 I have melee  4 surrender, hands up
 5 player is swinging      15 cooldown      5 panic and run
 6 my health               16 player health 6 taunt
 7 arms lost               17 random mood   7 memory 1
 8 leg lost                18 memory 1      8 memory 2
 9 pain                    19 memory 2
"""
import json
import os
import numpy as np

N_IN, HIDDEN, N_OUT = 20, (16, 12), 9
SIZES = (N_IN,) + HIDDEN + (N_OUT,)
N_PARAMS = sum(SIZES[i] * SIZES[i + 1] + SIZES[i + 1] for i in range(len(SIZES) - 1))
PERSONALITIES = ("brave", "coward", "sly")
WEIGHTS_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "weights.json")


def unpack(theta):
    """theta (..., N_PARAMS) -> list of (W, b)"""
    out, k = [], 0
    for i in range(len(SIZES) - 1):
        a, b = SIZES[i], SIZES[i + 1]
        w = theta[..., k:k + a * b].reshape(theta.shape[:-1] + (a, b))
        k += a * b
        out.append((w, theta[..., k:k + b]))
        k += b
    return out


def forward(layers, x):
    for w, b in layers:
        x = np.tanh(np.matmul(x, w) + b[..., None, :])
    return x


class Brains:
    def __init__(self, path=WEIGHTS_FILE):
        with open(path) as fh:
            data = json.load(fh)
        self.layers = {name: unpack(np.array(v)) for name, v in data["brains"].items()}

    def think(self, personality, obs):
        x = np.asarray(obs, float)[None, :]
        return forward(self.layers.get(personality, self.layers["brave"]), x)[0]
