local OptionalRules = require(
    ReplicatedStorage:WaitForChild("Shared"):WaitForChild("OptionalRules")
)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local rules = OptionalRules.make()
local setRule = ReplicatedStorage:WaitForChild("SetRule")

button.Activated:Connect(function()
    setRule:FireServer("Stacking", true)
end)