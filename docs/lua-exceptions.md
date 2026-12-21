# Отступления от правил Allods-Lua

Норма — [`tools/allods-lua/docs/conventions.md`](../tools/allods-lua/docs/conventions.md).
Каждое отступление от неё записано здесь отдельным пунктом, а в коде ссылается на
свой пункт:

```lua
pcall(f) -- luacheck: read globals pcall (docs/lua-exceptions.md#1)
```

Для lua-language-server ссылка стоит строкой выше:

```lua
-- см. docs/lua-exceptions.md#2
---@diagnostic disable-next-line: need-check-nil
```

Гейт (`tools/allods-lua/lint.sh`) проверяет, что у каждой директивы есть номер,
пункт с этим номером существует, а сама директива ещё что-то подавляет.
**Номера стабильны: на них ссылается код — не перенумеровывать.** Снятый пункт
остаётся с пометкой «(снят)».

## 1. pcall-долг бэкенда (снят)

Виджеты и обработчики вызываются напрямую. Необязательные элементы пула
прокрутки ищутся через GetChildUnchecked.
