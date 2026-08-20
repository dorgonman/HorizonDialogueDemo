#include "Misc/AutomationTest.h"

#if WITH_DEV_AUTOMATION_TESTS

#include "Engine/GameEngine.h"
#include "Engine/GameInstance.h"
#include "Engine/World.h"
#include "HorizonDialogueSystem.h"
#include "Misc/ConfigCacheIni.h"
#include "UObject/SoftObjectPath.h"
#include "Util/HorizonGameInstance.h"

namespace
{
constexpr TCHAR GameMapsSettingsSection[] = TEXT("/Script/EngineSettings.GameMapsSettings");
constexpr TCHAR GameInstanceClassKey[] = TEXT("GameInstanceClass");
constexpr TCHAR ExpectedGameInstanceClassPath[] = TEXT("/Script/HorizonFramework.HorizonGameInstance");
}

IMPLEMENT_SIMPLE_AUTOMATION_TEST(
    FHorizonDialogueDemoFrameworkGameInstanceStartupSmokeTest,
    "Plugin.SmokeTest.HorizonDialogue.Startup.FrameworkGameInstance",
    EAutomationTestFlags_ApplicationContextMask | EAutomationTestFlags::ProductFilter)

bool FHorizonDialogueDemoFrameworkGameInstanceStartupSmokeTest::RunTest(const FString& Parameters)
{
    FString ConfiguredClassPath;
    const bool bFoundConfiguredClass = GConfig && GConfig->GetString(
        GameMapsSettingsSection,
        GameInstanceClassKey,
        ConfiguredClassPath,
        GEngineIni);

    TestTrue(TEXT("GameInstanceClass is present in the merged engine config."), bFoundConfiguredClass);
    if (!bFoundConfiguredClass)
    {
        return false;
    }

    TestEqual(
        TEXT("GameInstanceClass uses the Framework native class without a redirect."),
        ConfiguredClassPath,
        FString(ExpectedGameInstanceClassPath));

    UClass* ConfiguredClass = FSoftClassPath(ConfiguredClassPath).TryLoadClass<UGameInstance>();
    TestNotNull(TEXT("The configured GameInstance class resolves."), ConfiguredClass);
    TestTrue(
        TEXT("The configured class resolves exactly to UHorizonGameInstance."),
        ConfiguredClass == UHorizonGameInstance::StaticClass());

    UGameEngine* GameEngine = Cast<UGameEngine>(GEngine);
    TestNotNull(TEXT("A real UGameEngine is active."), GameEngine);
    if (!GameEngine)
    {
        return false;
    }

    UWorld* GameWorld = GameEngine->GetGameWorld();
    TestNotNull(TEXT("The GameEngine owns an active Game world."), GameWorld);
    if (!GameWorld)
    {
        return false;
    }

    TestTrue(
        TEXT("The active world has EWorldType::Game."),
        GameWorld->WorldType == EWorldType::Game);

    UGameInstance* GameInstance = GameWorld->GetGameInstance();
    TestNotNull(TEXT("The active Game world owns a GameInstance."), GameInstance);
    if (!GameInstance)
    {
        return false;
    }

    TestTrue(
        TEXT("The active GameInstance uses the configured class."),
        ConfiguredClass && GameInstance->GetClass() == ConfiguredClass);
    TestTrue(
        TEXT("The active GameInstance derives from UHorizonGameInstance."),
        GameInstance->IsA<UHorizonGameInstance>());

    UHorizonDialogueSystem* DialogueSystem = GameInstance->GetSubsystem<UHorizonDialogueSystem>();
    TestNotNull(TEXT("UHorizonDialogueSystem is initialized for the active GameInstance."), DialogueSystem);
    TestTrue(
        TEXT("UHorizonDialogueSystem is owned by the active GameInstance."),
        DialogueSystem && DialogueSystem->GetGameInstance() == GameInstance);

    return !HasAnyErrors();
}

#endif
