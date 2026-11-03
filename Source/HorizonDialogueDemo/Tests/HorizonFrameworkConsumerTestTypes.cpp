#include "HorizonFrameworkConsumerTestTypes.h"

#include "Event/HorizonSceneEvent.h"
#include "Event/Scene/HorizonDialogueEventChangeScene.h"
#include "Kismet/GameplayStatics.h"

#include UE_INLINE_GENERATED_CPP_BY_NAME(HorizonFrameworkConsumerTestTypes)

void UHFWConsumerGameInstance::RegisterTestDelegates()
{
    RegisterLoadingScreenDelegates();
    RegisterApplicationLifecycleDelegate();
}

void UHFWConsumerGameInstance::UnregisterTestDelegates()
{
    UnregisterLoadingScreenDelegates();
    UnregisterApplicationLifecycleDelegate();
}

bool UHFWConsumerGameInstance::HasTestDelegates() const
{
    return AreLoadingScreenDelegatesRegistered() && IsApplicationLifecycleDelegateRegistered();
}

void UHFWConsumerGameInstance::OnPrepareLoadingScreen_Implementation() { ++Prepares; }
void UHFWConsumerGameInstance::OnBeginLoadingScreen_Implementation(const FString&) { ++PreLoads; }
void UHFWConsumerGameInstance::OnEndLoadingScreen_Implementation(UWorld*) { ++PostLoads; }

UHorizonSaveGame* UHFWConsumerGameInstance::CreateSaveGameObject(TSubclassOf<UHorizonSaveGame> Class)
{
    ++Creates;
    return Super::CreateSaveGameObject(Class);
}

UHorizonSaveGame* UHFWConsumerGameInstance::LoadSaveGameObject(const FString& Slot, int32 User)
{
    ++Loads;
    LastLoadSlot = Slot;
    LastLoadUser = User;
    return SavedBytes.IsEmpty() ? nullptr : Cast<UHorizonSaveGame>(UGameplayStatics::LoadGameFromMemory(SavedBytes));
}

bool UHFWConsumerGameInstance::WriteSaveGameObject(UHorizonSaveGame* Save, const FString& Slot, int32 User)
{
    ++Writes;
    LastWriteSlot = Slot;
    LastWriteUser = User;
    return bWriteSucceeds && UGameplayStatics::SaveGameToMemory(Save, SavedBytes);
}

AHFWConsumerDialogueScene::AHFWConsumerDialogueScene() { TweenSystemClass = nullptr; }
void AHFWConsumerDialogueScene::InitWidget() {}
void AHFWConsumerDialogueScene::DestroyWidget() {}
void AHFWConsumerDialogueScene::OnEnter()
{
    ++Enters;
    if (Trace) { Trace->Add(Label + TEXT(".enter")); }
    Super::OnEnter();
}
void AHFWConsumerDialogueScene::OnExit()
{
    ++Exits;
    if (Trace) { Trace->Add(Label + TEXT(".exit")); }
    Super::OnExit();
}
AHFWConsumerCachedDialogueScene::AHFWConsumerCachedDialogueScene() { bShouldCache = true; }

void UHFWConsumerObserver::ObserveTop(AHorizonSceneBase* Previous, AHorizonSceneBase* Current)
{
    if (Top) { Top(Previous, Current); }
}
void UHFWConsumerObserver::ObserveFrameworkIn(UHorizonSceneEvent* Event)
{
    if (FrameworkIn) { FrameworkIn(Event); }
}
void UHFWConsumerObserver::ObserveDialogueFinished(UHorizonDialogueEventChangeScene* Event)
{
    if (DialogueFinished) { DialogueFinished(Event); }
}
