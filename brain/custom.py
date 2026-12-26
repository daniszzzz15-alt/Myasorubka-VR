"""Твои собственные правила поверх нейросети. Сохрани файл — сервер перечитает его на ходу.

obs    — 20 чисел о ситуации (расшифровка в model.py)
action — 9 решений от -1 до 1, их можно менять:
         0 вперёд/назад, 1 вбок, 2 атака, 3 уклон, 4 сдаться, 5 паника, 6 дразнить
memory — словарь, свой у каждого NPC: сюда можно записывать что угодно
Вернуть строку — NPC скажет её вслух."""
import random


def react(npc_id, brain, obs, action, memory):
    aimed = obs[2] > 0.5
    health = obs[6]
    pain = obs[9]

    if pain > memory.get("pain", 0.0) + 0.15:
        memory["hits"] = memory.get("hits", 0) + 1
    memory["pain"] = pain

    # злопамятный: получил три раза и ещё стоит на ногах — звереет
    if memory.get("hits", 0) >= 3 and health > 0.3 and brain == "brave":
        first = not memory.get("rage")
        memory["rage"] = True
        action[0], action[2], action[4], action[5] = 1.0, 1.0, -1.0, -1.0
        if first:
            return "Всё, тебе конец!"

    if aimed and health < 0.35 and random.random() < 0.03:
        return random.choice(["У меня семья!", "Давай договоримся!", "Я просто тут работаю!"])
    return None
