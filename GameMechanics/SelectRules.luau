local SelectRules = {}

function SelectRules.setRule(setRuleRemote, ruleName, value)
    if setRuleRemote then
        setRuleRemote:FireServer(ruleName, value)
    end
end

return SelectRules