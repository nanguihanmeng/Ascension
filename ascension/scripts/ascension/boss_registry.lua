-- Register each encounter in load order and collect its assets and prefabs.
local M = {}

function M.install(boss_api, assets, prefabs)
    local release_assets, release_prefabs, seen_prefabs = assets or {}, prefabs or {}, {}
    for _, name in ipairs(release_prefabs) do
        seen_prefabs[name] = true
    end

    local function install_boss(installer)
        local Assets, PrefabFiles = installer(boss_api)
        for _, asset in ipairs(Assets or {}) do
            release_assets[#release_assets + 1] = asset
        end
        for _, name in ipairs(PrefabFiles or {}) do
            if not seen_prefabs[name] then
                seen_prefabs[name] = true
                release_prefabs[#release_prefabs + 1] = name
            end
        end
    end

    install_boss(require("ascension.bosses.minotaur.install"))
    install_boss(require("ascension.bosses.deerclops.install"))
    install_boss(require("ascension.bosses.bearger.install"))
    install_boss(require("ascension.bosses.mutatedwarg.install"))
    install_boss(require("ascension.bosses.toadstool.install"))
    install_boss(require("ascension.bosses.mutateddeerclops.install"))
    install_boss(require("ascension.bosses.antlion.install"))
    install_boss(require("ascension.bosses.klaus.install"))
    install_boss(require("ascension.bosses.dragonfly.install"))
    install_boss(require("ascension.bosses.moose.install"))
    install_boss(require("ascension.bosses.mutatedbearger.install"))
    install_boss(require("ascension.bosses.daywalker.install"))
    install_boss(require("ascension.bosses.daywalker2.install"))
    install_boss(require("ascension.bosses.stalker_atrium.install"))
    install_boss(require("ascension.bosses.shadow_chess.install"))

    return release_assets, release_prefabs
end

return M
