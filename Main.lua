local _, ns = ...

ns.Api.Client.OnAddonLoaded(function()
    NewEraToolsDB = ns.Database.Load(NewEraToolsDB)
    ns.Modules.Start(NewEraToolsDB)
    ns.Api.MessageProtocolComm.Enable()
end)

_G.NET_RFH = ns.RaidFrameHighlightManager
