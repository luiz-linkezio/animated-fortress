--@ module = true
-- Job name -> {motion, tool}. Keyed by NAME so renumbering in a game update cannot mislead.
-- 'still' = deliberately motionless. A name that is not listed here trembles once.
JOBS, STILL = {}, {}
local function set(motion, tool, names)
    for name in names:gmatch('%S+') do JOBS[name] = {motion, tool} end
end
for n in ([[Sleep Rest CauseTrouble ReportCrime Kidnap]]):gmatch('%S+') do STILL[n] = true end

set('hammer', 'hammer', 'MakeWeapon ForgeAnvil MakeArmor MakeHelm MakeShield MakeAmmo MakeBallistaArrowHead MakeChain ConstructGrate')
set('hammer', 'tongs', 'SmeltOre MeltMetalObject ExtractMetalStrands StrangeMoodForge StrangeMoodMagmaForge')
set('tap', 'hammer', 'MintCoins StudWith MakeCage MakeAnimalTrap MakeBarrel MakeBucket ConstructBin')
set('tap', 'mallet', 'ConstructBuilding DestroyBuilding RemoveConstruction RemoveStairs ConstructCatapultParts ConstructBallistaParts ConstructBoltThrowerParts')
set('tap', 'chisel', 'SmoothWall SmoothFloor DetailWall DetailFloor CarveFortification CarveTrack ConstructStatue ConstructSlab EngraveSlab ConstructQuern ConstructMillstone ConstructBlocks StrangeMoodMason')
set('tap', 'gem', 'CutGems CutGlass EncrustWithGems EncrustWithGlass EncrustWithStones DecorateWith PolishStones MakeGem StrangeMoodJeweller')
set('tap', 'knife', 'MakeCrafts MakeToy MakeTotem MakeTool MakeFigurine MakeAmulet MakeScepter MakeCrown MakeRing MakeEarring MakeBracelet MakeGoblet MakeFlask StrangeMoodCrafter StrangeMoodBrooding StrangeMoodFell')
set('saw', 'saw', 'ConstructDoor ConstructFloodgate ConstructBed ConstructThrone ConstructCoffin ConstructTable ConstructChest ConstructArmorStand ConstructWeaponRack ConstructCabinet ConstructHatchCover MakePipeSection ConstructSplint ConstructCrutch ConstructTractionBench StrangeMoodCarpenter StrangeMoodBowyer')
set('chop', 'cleaver', 'FellTree ButcherAnimal SlaughterAnimal ExtractFromLandAnimal GeldAnimal ExecuteCriminal')
set('chop', nil, 'Dig CarveUpwardStaircase CarveDownwardStaircase CarveUpDownStaircase CarveRamp DigChannel')
set('pluck', 'sickle', 'HarvestPlants GatherPlants')
set('pluck', 'seeds', 'PlantSeeds FertilizeField')
set('pluck', nil, 'CollectWebs CollectSand CollectClay CollectHiveProducts InstallColonyInHive HuntVermin CatchLiveFish')
set('stir', 'ladle', 'PrepareMeal MakeWindow MakeLye MakePotashFromLye MakePotashFromAsh MakeAsh MakeCharcoal MakeRawGlass StrangeMoodGlassmaker MixDye ProcessPlantsVial ProcessPlantsBarrel ExtractFromPlants')
set('knead', nil, 'MakeCheese MillPlants ProcessPlants')
set('knead', 'bucket', 'MilkCreature')
set('stitch', 'needle', 'MakePants MakeGloves MakeShoes ConstructBag MakeBackpack MakeQuiver SewImage StrangeMoodTanner')
set('stitch', nil, 'WeaveCloth SpinThread StrangeMoodWeaver')
set('stitch', 'shears', 'ShearCreature')
set('stitch', 'knife', 'PrepareRawFish ExtractFromRawFish')
set('scrub', 'broom', 'Clean CleanTrap')
set('scrub', 'brush', 'CleanSelf DyeThread DyeCloth DyeLeather CleanPatient')
set('pour', 'jug', 'FillWaterskin FillWaterskinItem DrainAquarium FillAquarium FillPond GiveWater GiveWaterPet')
set('consume', 'bowl', 'Eat')
set('consume', 'jug', 'Drink DrinkItem DrinkBlood')
set('write', 'quill', 'ManageWorkOrders UpdateStockpileRecords CollectTaxes InterrogateSubject')
set('pump', nil, 'OperatePump')
set('pull', nil, 'PullLever LinkBuildingToTrigger PushTrackVehicle PlaceTrackVehicle')
set('tap', 'wrench', 'ConstructMechanisms MakeTrapComponent LoadCageTrap LoadStoneTrap LoadWeaponTrap BaitTrap StrangeMoodMechanics')
set('cast', 'rod', 'Fish')
set('pet', 'bandage', 'DiagnosePatient DressWound Surgery Suture SetBone PlaceInTraction ImmobilizeBreak ApplyCast RecoverWounded BringCrutch')
set('pet', 'lead', 'TameVermin TameAnimal ChainAnimal UnchainAnimal UnchainPet ReleaseLargeCreature ReleasePet ReleaseSmallCreature HandleSmallCreature HandleLargeCreature CageLargeCreature CageSmallCreature PenLargeAnimal PenSmallAnimal PitLargeAnimal PitSmallAnimal TrainHuntingAnimal TrainWarAnimal TrainAnimal CatchLiveLandAnimal')
set('pet', 'bowl', 'GiveFood GiveFoodPet RecoverPet')
set('present', nil, 'BringItemToDepot BringItemToShop TradeAtDepot PutItemOnDisplay SeekArtifact HeistItem AcceptHeistItem GoShopping GoShoppingSpecific SeekInfant')
set('heave', nil, 'GetProvisions StoreOwnedItem PlaceItemInTomb StoreItemInStockpile StoreItemInBag StoreItemInLocation StoreWeapon StoreArmor StoreItemInBarrel StoreItemInBin PickupEquipment DumpItem StoreSquadEquipmentItem StoreItemInVehicle ReturnKill LoadCatapult LoadBallista LoadBoltThrower FireCatapult FireBallista FireBoltThrower AssembleSiegeAmmo')
set('chop', nil, 'Hunt BeatCriminal StartingFistFight GuardTaxCollector')

-- A generic build job looks like the workshop it happens in.
local SHOP = {Carpenters={'saw','saw'}, Masons={'tap','chisel'}, MetalsmithsForge={'hammer','hammer'},
    MagmaForge={'hammer','hammer'}, Craftsdwarfs={'tap','knife'}, Leatherworks={'stitch','needle'},
    Clothiers={'stitch','needle'}, Kitchen={'stir','ladle'}, Still={'stir','ladle'}, Mechanics={'tap','wrench'}}

function lookup(name, workshop)
    if STILL[name] then return 'still' end
    local by_shop = workshop and SHOP[workshop]
    if by_shop and (name:match('^Construct') or name:match('^Make') or name == 'CustomReaction') then
        return by_shop[1], by_shop[2]
    end
    if name == 'CustomReaction' then return 'stir', 'ladle' end
    local j = JOBS[name]
    if not j then return nil end
    return j[1], j[2]
end

-- unit actions that are not something to see by themselves. Attack is animated, Job follows
-- JOBS above; any other action, including ones a future update adds, shakes actor and target.
QUIET_ACTIONS = {
    None=true,  -- empty action slots, present all the time
    Move=true, Job=true, Talk=true, Climb=true, Jump=true, HoldTerrain=true, ReleaseTerrain=true,
    Unsteady=true, Dodge=true, Recover=true, StandUp=true, LieDown=true, JobRecover=true,
    PostShootRecovery=true,
}
TARGET_FIELDS = {'target_unit_id', 'unit_id', 'target_unid', 'target_unit'}
