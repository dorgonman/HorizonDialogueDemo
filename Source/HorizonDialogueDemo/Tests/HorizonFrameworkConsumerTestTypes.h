#pragma once

#include "Actor/Scene/HorizonDialogueScene.h"
#include "Component/HorizonDialogueQueueComponent.h"
#include "Util/HorizonGameInstance.h"

#include "HorizonFrameworkConsumerTestTypes.generated.h"

class UHorizonSceneEvent;
class UHorizonDialogueEventChangeScene;

// Test-only persistence transport. Production materialization, ownership and serialization still run.
UCLASS(Transient)
class UHFWConsumerGameInstance : public UHorizonGameInstance
{
    GENERATED_BODY()
public:
    void RegisterTestDelegates();
    void UnregisterTestDelegates();
    bool HasTestDelegates() const;
    virtual void OnPrepareLoadingScreen_Implementation() override;
    virtual void OnBeginLoadingScreen_Implementation(const FString& MapName) override;
    virtual void OnEndLoadingScreen_Implementation(UWorld* World) override;

    TArray<uint8> SavedBytes;
    FString LastLoadSlot;
    FString LastWriteSlot;
    int32 LastLoadUser = INDEX_NONE;
    int32 LastWriteUser = INDEX_NONE;
    int32 Creates = 0;
    int32 Loads = 0;
    int32 Writes = 0;
    int32 PreLoads = 0;
    int32 PostLoads = 0;
    int32 Prepares = 0;
    bool bWriteSucceeds = true;
protected:
    virtual UHorizonSaveGame* CreateSaveGameObject(TSubclassOf<UHorizonSaveGame> Class) override;
    virtual UHorizonSaveGame* LoadSaveGameObject(const FString& Slot, int32 User) override;
    virtual bool WriteSaveGameObject(UHorizonSaveGame* Save, const FString& Slot, int32 User) override;
};

UCLASS(Transient)
class UHFWConsumerContext : public UObject
{
    GENERATED_BODY()
};

UCLASS(Transient, NotPlaceable)
class AHFWConsumerDialogueScene : public AHorizonDialogueScene
{
    GENERATED_BODY()
public:
    AHFWConsumerDialogueScene();
    virtual void InitWidget() override;
    virtual void DestroyWidget() override;
    virtual void OnEnter() override;
    virtual void OnExit() override;
    int32 Enters = 0;
    int32 Exits = 0;
    FString Label;
    TArray<FString>* Trace = nullptr;
};

UCLASS(Transient, NotPlaceable)
class AHFWConsumerCachedDialogueScene : public AHFWConsumerDialogueScene
{
    GENERATED_BODY()
public:
    AHFWConsumerCachedDialogueScene();
};

UCLASS(Transient)
class UHFWConsumerQueue : public UHorizonDialogueQueueComponent
{
    GENERATED_BODY()
public:
    bool IsPendingEmpty() const { return DialogueInfoQueue.IsEmpty(); }
    AHorizonDialogueScene* TrackedScene() const { return CurrentDialogueScene.Get(); }
};

UCLASS(Transient)
class UHFWConsumerObserver : public UObject
{
    GENERATED_BODY()
public:
    UFUNCTION()
    void ObserveTop(AHorizonSceneBase* Previous, AHorizonSceneBase* Current);
    UFUNCTION()
    void ObserveFrameworkIn(UHorizonSceneEvent* Event);
    UFUNCTION()
    void ObserveDialogueFinished(UHorizonDialogueEventChangeScene* Event);
    TFunction<void(AHorizonSceneBase*, AHorizonSceneBase*)> Top;
    TFunction<void(UHorizonSceneEvent*)> FrameworkIn;
    TFunction<void(UHorizonDialogueEventChangeScene*)> DialogueFinished;
};
