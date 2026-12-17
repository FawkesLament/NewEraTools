local _, ns = ...

ns.Api.Client.OnAddonLoaded(function()
    NewEraToolsDB = ns.Database.Load(NewEraToolsDB)
    ns.Modules.Start(NewEraToolsDB)

    local bossAlert = ns.Modules.Get("BossAlert")
    if bossAlert and ns.RaidFrameHighlight then
        ns.RaidFrameHighlight.SetStyleProvider(function()
            return bossAlert:GetRaidFrameHighlightStyle()
        end)
        if bossAlert.SetRaidFrameHighlightHandler then
            bossAlert:SetRaidFrameHighlightHandler(ns.RaidFrameHighlight.CreateSettingsHandler())
        end
        ns.RaidFrameHighlight.WarmUp()
        ns.RaidFrameHighlight.RefreshAllStyles()
    end

    ns.Api.MessageProtocolComm.Enable()
end)
