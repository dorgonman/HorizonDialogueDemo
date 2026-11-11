#if WITH_DEV_AUTOMATION_TESTS

#include "HorizonFrameworkConsumerTestTypes.h"

#include "Actor/HorizonSceneManager.h"
#include "Actor/Scene/HorizonScene.h"
#include "Component/HorizonDialogueEngine.h"
#include "Engine/Engine.h"
#include "Engine/NetworkDelegates.h"
#include "Engine/World.h"
#include "Event/HorizonChangeSceneEvent.h"
#include "Event/HorizonPushSceneEvent.h"
#include "Event/HorizonRemoveSceneEvent.h"
#include "Event/Scene/HorizonDialogueEventChangeScene.h"
#include "HorizonDialogueDelegates.h"
#include "HorizonDialogueSystem.h"
#include "HorizonSceneSystem.h"
#include "Kismet/GameplayStatics.h"
#include "Misc/AutomationTest.h"
#include "Misc/CoreDelegates.h"
#include "Misc/ScopeExit.h"
#include "MoviePlayer.h"
#include "Tests/AutomationCommon.h"
#include "UObject/GarbageCollection.h"
#include "UObject/StrongObjectPtr.h"
#include "UObject/UObjectGlobals.h"

constexpr auto ConsumerFlags = EAutomationTestFlags::EditorContext | EAutomationTestFlags::ProductFilter;

namespace HFWConsumer
{
// Standalone test worlds temporarily replace these engine-wide single-cast bindings.
class FNetworkBindings
{
public:
    ~FNetworkBindings()
    {
        FNetDelegates::OnReceivedNetworkEncryptionToken = Token;
        FNetDelegates::OnReceivedNetworkEncryptionAck = Ack;
        FNetDelegates::OnReceivedNetworkEncryptionFailure = Failure;
    }
private:
    decltype(FNetDelegates::OnReceivedNetworkEncryptionToken) Token = FNetDelegates::OnReceivedNetworkEncryptionToken;
    decltype(FNetDelegates::OnReceivedNetworkEncryptionAck) Ack = FNetDelegates::OnReceivedNetworkEncryptionAck;
    decltype(FNetDelegates::OnReceivedNetworkEncryptionFailure) Failure = FNetDelegates::OnReceivedNetworkEncryptionFailure;
};

class FInstance
{
    FNetworkBindings RestoreNetworkBindings;
public:
    FInstance() : Instance(NewObject<UHFWConsumerGameInstance>(GEngine))
    {
        Instance->InitializeStandalone();
        Instance->OnStart();
    }
    ~FInstance()
    {
        Shutdown();
        if (UWorld* World = ShutdownWorld.Get())
        {
            if (World->HasBegunPlay()) { World->EndPlay(EEndPlayReason::Quit); }
            GEngine->DestroyWorldContext(World);
            if (World->IsRooted()) { World->RemoveFromRoot(); }
            World->DestroyWorld(false);
        }
    }
    void Shutdown()
    {
        if (!bShutdown)
        {
            ShutdownWorld.Reset(Instance->GetWorld());
            Instance->Shutdown();
            bShutdown = true;
        }
    }
    bool Travel(FAutomationTestBase& Test)
    {
        FString Error;
        const FURL URL(nullptr, TEXT("/Engine/Maps/Entry?game=/Script/Engine.GameModeBase"), TRAVEL_Absolute);
        const bool bLoaded = GEngine->LoadMap(*Instance->GetWorldContext(), URL, nullptr, Error);
        return Test.TestTrue(TEXT("Isolated Engine Entry map loads: ") + Error, bLoaded);
    }
    TStrongObjectPtr<UHFWConsumerGameInstance> Instance;
private:
    bool bShutdown = false;
    TStrongObjectPtr<UWorld> ShutdownWorld;
};

class FWorld
{
    FNetworkBindings RestoreNetworkBindings;
public:
    bool Initialize(FAutomationTestBase& Test)
    {
        return Test.TestTrue(TEXT("Create consumer game world"), World.CreateTestWorld(EWorldType::Game))
            && Test.TestTrue(TEXT("Begin consumer game world"), World.BeginPlayInTestWorld());
    }
    UWorld* Get() const { return World.GetTestWorld(); }
    FTestWorldWrapper World;
};

AHFWConsumerDialogueScene* Push(FAutomationTestBase& Test, AHorizonSceneManager* Manager,
    TSubclassOf<AHorizonSceneBase> Class = AHFWConsumerDialogueScene::StaticClass())
{
    UHorizonPushSceneEvent* Event = Manager->PushSceneByClass(Class);
    AHFWConsumerDialogueScene* Scene = Event ? Cast<AHFWConsumerDialogueScene>(Event->GetTransInScene()) : nullptr;
    if (!Test.TestNotNull(TEXT("Consumer push event"), Event)
        || !Test.TestNotNull(TEXT("Consumer Dialogue scene"), Scene)) { return nullptr; }
    Manager->Tick(0.0f);
    Manager->Tick(0.0f);
    Scene->Tick(0.0f);
    Test.TestTrue(TEXT("Consumer push succeeds"), Event->IsFinished() && !Event->WasCancelled());
    Manager->Tick(0.0f);
    return Scene;
}

UHFWConsumerQueue* Queue(UWorld* World, AHorizonSceneManager* Manager)
{
    AActor* Owner = World->SpawnActor<AActor>();
    if (!Owner) { return nullptr; }
    UHFWConsumerQueue* Result = NewObject<UHFWConsumerQueue>(Owner);
    Owner->AddInstanceComponent(Result);
    Result->RegisterComponent();
    Result->SetSceneManager(Manager);
    return Result;
}

void Pump(UHorizonDialogueQueueComponent* Queue) { Queue->TickComponent(0.0f, LEVELTICK_All, nullptr); }
}

IMPLEMENT_SIMPLE_AUTOMATION_TEST(FHFWConsumerSaveTest,
    "Plugin.UnitTests.HorizonFramework.Consumer.GameInstance.FirstRunSaveAndDialogue", ConsumerFlags)
bool FHFWConsumerSaveTest::RunTest(const FString&)
{
    HFWConsumer::FInstance Session;
    UHFWConsumerGameInstance* Instance = Session.Instance.Get();
    UHorizonDialogueSystem* Dialogue = Instance->GetSubsystem<UHorizonDialogueSystem>();
    if (!TestNotNull(TEXT("Actual Dialogue GameInstance subsystem initializes"), Dialogue)) { return false; }
    UHorizonSaveGame* Save = Instance->GetSaveGame();
    if (!TestNotNull(TEXT("Fresh save materializes"), Save)) { return false; }
    TestTrue(TEXT("First run is observable after subsystem startup"), Save->bFirstAppRun);
    TestEqual(TEXT("Materialization has no persistence side effect"), Instance->Writes, 0);
    TestEqual(TEXT("Existing default slot is preserved"), Instance->LastLoadSlot, FString(TEXT("HorizonSaveGame")));
    TestEqual(TEXT("Existing default user is preserved"), Instance->LastLoadUser, 0);
    TestFalse(TEXT("Save ownership does not permanently root the object"), Save->IsRooted());
    TWeakObjectPtr<UHorizonSaveGame> WeakSave = Save;
    CollectGarbage(RF_NoFlags, true);
    if (!TestTrue(TEXT("GameInstance UPROPERTY retains save through GC"), WeakSave.IsValid())) { return false; }
    TestTrue(TEXT("Materialized identity survives GC"), Instance->GetSaveGame() == WeakSave.Get());

    Instance->bWriteSucceeds = false;
    FCoreDelegates::ApplicationWillEnterBackgroundDelegate.Broadcast();
    TestTrue(TEXT("Failed background persistence preserves first-run observation"), Save->bFirstAppRun);
    Instance->bWriteSucceeds = true;
    FCoreDelegates::ApplicationWillEnterBackgroundDelegate.Broadcast();
    TestFalse(TEXT("Successful background persistence consumes first run"), Save->bFirstAppRun);
    TestEqual(TEXT("Background broadcasts write once each"), Instance->Writes, 2);
    TestEqual(TEXT("Write retains slot identity"), Instance->LastWriteSlot, Instance->LastLoadSlot);
    TestEqual(TEXT("Write retains user identity"), Instance->LastWriteUser, Instance->LastLoadUser);
    TStrongObjectPtr<UHorizonSaveGame> Reloaded(Cast<UHorizonSaveGame>(
        UGameplayStatics::LoadGameFromMemory(Instance->SavedBytes)));
    if (TestNotNull(TEXT("Engine serialization round-trip succeeds"), Reloaded.Get()))
    {
        TestFalse(TEXT("Serialized first-run state stays consumed"), Reloaded->bFirstAppRun);
        TestEqual(TEXT("Serialized slot property is preserved"), Reloaded->SaveSlotName, Save->SaveSlotName);
        TestEqual(TEXT("Serialized user property is preserved"), Reloaded->UserIndex, Save->UserIndex);
    }
    HFWConsumer::FInstance ReloadSession;
    ReloadSession.Instance->SavedBytes = Instance->SavedBytes;
    UHorizonSaveGame* Existing = ReloadSession.Instance->GetSaveGame();
    TestTrue(TEXT("Existing serialized save is loaded rather than recreated as first run"),
        Existing && !Existing->bFirstAppRun);
    TestEqual(TEXT("Loading existing data does not rewrite it"), ReloadSession.Instance->Writes, 0);
    return true;
}

IMPLEMENT_SIMPLE_AUTOMATION_TEST(FHFWConsumerDelegateTest,
    "Plugin.UnitTests.HorizonFramework.Consumer.GameInstance.ExactDelegateTeardown", ConsumerFlags)
bool FHFWConsumerDelegateTest::RunTest(const FString&)
{
    HFWConsumer::FInstance First;
    HFWConsumer::FInstance Peer;
    UHFWConsumerGameInstance* Instance = First.Instance.Get();
    Instance->RegisterTestDelegates();
    Instance->RegisterTestDelegates();
    TestTrue(TEXT("Repeated lifecycle registration remains active"), Instance->HasTestDelegates());
    Instance->GetSaveGame();
    Peer.Instance->GetSaveGame();
    auto Broadcast = [&]()
    {
        FCoreUObjectDelegates::PreLoadMap.Broadcast(TEXT("ConsumerDelegateProbe"));
        FCoreUObjectDelegates::PostLoadMapWithWorld.Broadcast(Instance->GetWorld());
        if (GetMoviePlayer()) { GetMoviePlayer()->OnPrepareLoadingScreen().Broadcast(); }
        FCoreDelegates::ApplicationWillEnterBackgroundDelegate.Broadcast();
    };
    Broadcast();
    TestEqual(TEXT("Pre-load callback occurs exactly once"), Instance->PreLoads, 1);
    TestEqual(TEXT("Post-load callback occurs exactly once"), Instance->PostLoads, 1);
    TestEqual(TEXT("Movie callback occurs exactly once"), Instance->Prepares, GetMoviePlayer() ? 1 : 0);
    TestEqual(TEXT("Background callback occurs exactly once"), Instance->Writes, 1);
    FCoreDelegates::GetApplicationWillTerminateDelegate().Broadcast();
    TestEqual(TEXT("Terminate has no assumed persistence callback; background is authoritative"), Instance->Writes, 1);
    First.Shutdown();
    TestEqual(TEXT("Orderly shutdown persists materialized save once"), Instance->Writes, 2);
    Broadcast();
    TestFalse(TEXT("Shutdown removes all exact lifecycle handles"), Instance->HasTestDelegates());
    TestEqual(TEXT("Removed pre-load callback stays silent"), Instance->PreLoads, 1);
    TestEqual(TEXT("Removed post-load callback stays silent"), Instance->PostLoads, 1);
    TestEqual(TEXT("Removed movie callback stays silent"), Instance->Prepares, GetMoviePlayer() ? 1 : 0);
    TestEqual(TEXT("Removed background callback stays silent"), Instance->Writes, 2);
    TestEqual(TEXT("Other GameInstance pre-load registration survives"), Peer.Instance->PreLoads, 2);
    TestEqual(TEXT("Other GameInstance post-load registration survives"), Peer.Instance->PostLoads, 2);
    TestEqual(TEXT("Other GameInstance movie registration survives"), Peer.Instance->Prepares, GetMoviePlayer() ? 2 : 0);
    TestEqual(TEXT("Other GameInstance background registration survives"), Peer.Instance->Writes, 2);
    TestNull(TEXT("Dialogue subsystem deinitializes alongside Framework"),
        Instance->GetSubsystem<UHorizonDialogueSystem>());
    return true;
}

IMPLEMENT_SIMPLE_AUTOMATION_TEST(FHFWConsumerTravelTest,
    "Plugin.UnitTests.HorizonFramework.Consumer.GameInstance.RealMapTravelAndTeardown", ConsumerFlags)
bool FHFWConsumerTravelTest::RunTest(const FString&)
{
    UWorld* OriginalWorld = GWorld;
    ON_SCOPE_EXIT { GWorld = OriginalWorld; };
    HFWConsumer::FInstance Session;
    UHFWConsumerGameInstance* Instance = Session.Instance.Get();
    UHorizonDialogueSystem* Dialogue = Instance->GetSubsystem<UHorizonDialogueSystem>();
    UHorizonSaveGame* Save = Instance->GetSaveGame();
    if (!TestNotNull(TEXT("Dialogue subsystem exists before real travel"), Dialogue)
        || !TestNotNull(TEXT("Save exists before real travel"), Save)) { return false; }
    if (!Session.Travel(*this)) { return false; }
    UWorld* Before = Instance->GetWorld();
    const TWeakObjectPtr<UWorld> BeforeIdentity = Before;
    UHorizonSceneSystem* BeforeSystem = Before->GetSubsystem<UHorizonSceneSystem>();
    if (!TestNotNull(TEXT("Source world subsystem exists"), BeforeSystem)) { return false; }
    AHorizonSceneManager* Manager = BeforeSystem->GetOrCreateDefaultSceneManager();
    TestTrue(TEXT("Source world default manager identity is stable"),
        Manager == BeforeSystem->GetOrCreateDefaultSceneManager());
    UHFWConsumerQueue* Queue = HFWConsumer::Queue(Before, Manager);
    TStrongObjectPtr<UHFWConsumerContext> Context(NewObject<UHFWConsumerContext>());
    if (!TestNotNull(TEXT("Real-world Dialogue queue exists"), Queue)) { return false; }
    TestTrue(TEXT("Consumer request enqueues"),
        Queue->EnqueueDialogueBySceneClass(Context.Get(), AHFWConsumerCachedDialogueScene::StaticClass(), false));
    HFWConsumer::Pump(Queue);
    if (!TestEqual(TEXT("Queue creates one pending Framework event"), Manager->GetNumSceneEvent(), 1)) { return false; }
    UHorizonPushSceneEvent* Pending = Cast<UHorizonPushSceneEvent>(Manager->GetSceneEventList()[0]);
    if (!TestNotNull(TEXT("Queue's pending event has push-event identity"), Pending)) { return false; }
    TWeakObjectPtr<UHorizonPushSceneEvent> WeakPending = Pending;
    TWeakObjectPtr<AHorizonSceneManager> OldManager = Manager;
    TWeakObjectPtr<UHFWConsumerQueue> OldQueue = Queue;
    TWeakObjectPtr<AHorizonSceneBase> OldScene = Pending->GetTransInScene();
    int32 Successes = 0;
    const FDelegateHandle Success = Pending->OnTransInFinishedNative.AddLambda([&](UHorizonSceneEvent*) { ++Successes; });
    ON_SCOPE_EXIT { if (WeakPending.IsValid()) { WeakPending->OnTransInFinishedNative.Remove(Success); } };
    // Observe terminal state before LoadMap's GC. Retaining a manager-owned event strongly here
    // would also retain its Outer world and invalidate the engine's unload acceptance gate.
    bool bCleanupObserved = false;
    bool bPendingCancelled = false;
    bool bQueueReleased = false;
    const FDelegateHandle Cleanup = FWorldDelegates::OnWorldCleanup.AddLambda(
        [&](UWorld* World, bool, bool)
        {
            if (World == Before && !bCleanupObserved)
            {
                bCleanupObserved = true;
                bPendingCancelled = Pending->IsFinished() && Pending->WasCancelled();
                bQueueReleased = Queue->IsPendingEmpty() && !Queue->TrackedScene();
            }
        });
    ON_SCOPE_EXIT { FWorldDelegates::OnWorldCleanup.Remove(Cleanup); };
    const int32 PreLoads = Instance->PreLoads;
    const int32 PostLoads = Instance->PostLoads;
    if (!Session.Travel(*this)) { return false; }
    UWorld* After = Instance->GetWorld();
    // LoadMap collects the old world before allocation, so its raw address can be reused.
    TestFalse(TEXT("Real LoadMap replaces world object identity"),
        BeforeIdentity.HasSameIndexAndSerialNumber(TWeakObjectPtr<UWorld>(After)));
    TestFalse(TEXT("Source world does not survive real LoadMap GC"), BeforeIdentity.IsValid());
    TestTrue(TEXT("GameInstance Dialogue subsystem persists across real LoadMap"),
        Instance->GetSubsystem<UHorizonDialogueSystem>() == Dialogue);
    TestTrue(TEXT("Save identity persists across real LoadMap"), Instance->GetSaveGame() == Save);
    TestTrue(TEXT("Travel has not consumed first run"), Save->bFirstAppRun);
    TestEqual(TEXT("Real travel fires one pre-load callback"), Instance->PreLoads, PreLoads + 1);
    TestEqual(TEXT("Real travel fires one post-load callback"), Instance->PostLoads, PostLoads + 1);
    TestTrue(TEXT("Real source-world cleanup is observed"), bCleanupObserved);
    TestTrue(TEXT("Old Framework event finishes through cancellation before world GC"), bPendingCancelled);
    TestEqual(TEXT("World teardown never manufactures success"), Successes, 0);
    TestTrue(TEXT("Old manager is torn down"), !OldManager.IsValid() || OldManager->IsActorBeingDestroyed());
    TestTrue(TEXT("Old managed scene is torn down"), !OldScene.IsValid() || OldScene->IsActorBeingDestroyed());
    TestTrue(TEXT("Old Dialogue queue releases active/pending association before world GC"), bQueueReleased);
    TestFalse(TEXT("Consumer event does not retain the unloaded world after travel GC"), WeakPending.IsValid());
    TestFalse(TEXT("Consumer queue does not survive unloaded world GC"), OldQueue.IsValid());
    UHorizonSceneSystem* AfterSystem = After->GetSubsystem<UHorizonSceneSystem>();
    if (!TestNotNull(TEXT("Destination world subsystem exists"), AfterSystem)) { return false; }
    AHorizonSceneManager* NewManager = AfterSystem->GetOrCreateDefaultSceneManager();
    TestTrue(TEXT("Destination manager belongs to destination world"), NewManager && NewManager->GetWorld() == After);
    TestTrue(TEXT("Destination manager identity is stable"), NewManager == AfterSystem->GetOrCreateDefaultSceneManager());
    Session.Shutdown();
    TestFalse(TEXT("Final teardown unregisters Framework delegates"), Instance->HasTestDelegates());
    TestNull(TEXT("Final teardown deinitializes Dialogue subsystem"), Instance->GetSubsystem<UHorizonDialogueSystem>());
    return true;
}

IMPLEMENT_SIMPLE_AUTOMATION_TEST(FHFWConsumerChangeTest,
    "Plugin.UnitTests.HorizonFramework.Consumer.Dialogue.ClearDefaultCallbackOrder", ConsumerFlags)
bool FHFWConsumerChangeTest::RunTest(const FString&)
{
    TArray<FString> Trace;
    HFWConsumer::FWorld World;
    if (!World.Initialize(*this)) { return false; }
    AHorizonSceneManager* Manager = World.Get()->GetSubsystem<UHorizonSceneSystem>()->GetOrCreateDefaultSceneManager();
    AHFWConsumerDialogueScene* Lower = HFWConsumer::Push(*this, Manager);
    AHFWConsumerDialogueScene* Outgoing = HFWConsumer::Push(*this, Manager);
    if (!Lower || !Outgoing) { return false; }
    Lower->Label = TEXT("lower"); Lower->Trace = &Trace;
    Outgoing->Label = TEXT("outgoing"); Outgoing->Trace = &Trace;
    ON_SCOPE_EXIT { Lower->Trace = nullptr; Outgoing->Trace = nullptr; };
    FHorizonDialogueEventChangeSceneParameters Parameters;
    TestTrue(TEXT("Dialogue's unchanged clear-scene default is true"), Parameters.bClearSceneStack);
    Parameters.SceneClass = AHFWConsumerDialogueScene::StaticClass();
    TStrongObjectPtr<UHorizonDialogueEventChangeScene> DialogueEvent(
        Outgoing->DialogueEngineComponent->CreateDialogueChangeScene(Parameters));
    if (!TestNotNull(TEXT("Production Dialogue factory creates change event"), DialogueEvent.Get())) { return false; }
    DialogueEvent->Init(Outgoing->DialogueEngineComponent);
    const FDelegateHandle DialoguePre = DialogueEvent->OnDialogueEventPreStartNative.AddLambda([&](auto*) { Trace.Add(TEXT("dialogue.pre")); });
    const FDelegateHandle DialogueStart = DialogueEvent->OnDialogueEventStartNative.AddLambda([&](auto*) { Trace.Add(TEXT("dialogue.start")); });
    ON_SCOPE_EXIT {
        DialogueEvent->OnDialogueEventPreStartNative.Remove(DialoguePre);
        DialogueEvent->OnDialogueEventStartNative.Remove(DialogueStart);
    };
    DialogueEvent->Processing(0.0f);
    TestFalse(TEXT("Dialogue event waits for Framework completion"), DialogueEvent->IsFinished());
    if (!TestEqual(TEXT("One Framework change request is pending"), Manager->GetNumSceneEvent(), 1)) { return false; }
    TStrongObjectPtr<UHorizonChangeSceneEvent> Event(Cast<UHorizonChangeSceneEvent>(Manager->GetSceneEventList()[0]));
    if (!TestNotNull(TEXT("Dialogue's request has change-event identity"), Event.Get())) { return false; }
    AHFWConsumerDialogueScene* Incoming = Cast<AHFWConsumerDialogueScene>(Event->GetTransInScene());
    if (!TestNotNull(TEXT("Incoming consumer scene"), Incoming)) { return false; }
    Incoming->Label = TEXT("incoming"); Incoming->Trace = &Trace;
    ON_SCOPE_EXIT { Incoming->Trace = nullptr; };
    TStrongObjectPtr<UHFWConsumerObserver> Observer(NewObject<UHFWConsumerObserver>());
    int32 TopChanges = 0;
    Observer->Top = [&](AHorizonSceneBase* Previous, AHorizonSceneBase* Current)
    {
        ++TopChanges;
        Trace.Add(TEXT("top.dynamic"));
        TestTrue(TEXT("Atomic top notification has outgoing and incoming identity"), Previous == Outgoing && Current == Incoming);
        TestFalse(TEXT("Top commit precedes Framework IsFinished"), Event->IsFinished());
    };
    Observer->FrameworkIn = [&](UHorizonSceneEvent* Completed)
    {
        Trace.Add(TEXT("framework.in.dynamic"));
        TestTrue(TEXT("Dynamic completion observes finished event and committed top"),
            Completed->IsFinished() && Manager->GetTopScene() == Incoming);
    };
    Observer->DialogueFinished = [&](UHorizonDialogueEventChangeScene* Completed)
    {
        Trace.Add(TEXT("dialogue.finished.dynamic"));
        TestTrue(TEXT("Dialogue completion observes its finished status"), Completed->IsFinished());
    };
    Manager->OnTopSceneChanged.AddDynamic(Observer.Get(), &UHFWConsumerObserver::ObserveTop);
    Event->OnTransInFinished.AddDynamic(Observer.Get(), &UHFWConsumerObserver::ObserveFrameworkIn);
    DialogueEvent->OnDialogueEventFinished.AddDynamic(Observer.Get(), &UHFWConsumerObserver::ObserveDialogueFinished);
    const FDelegateHandle Top = Manager->OnTopSceneChangedNative.AddLambda([&](auto*, auto*) { Trace.Add(TEXT("top.native")); });
    const FDelegateHandle FrameworkOut = Event->OnTransOutFinishedNative.AddLambda([&](auto*)
    {
        Trace.Add(TEXT("framework.out"));
        TestFalse(TEXT("Transition-out callback does not finish change event"), Event->IsFinished());
    });
    const FDelegateHandle FrameworkIn = Event->OnTransInFinishedNative.AddLambda([&](auto*) { Trace.Add(TEXT("framework.in.native")); });
    const FDelegateHandle DialogueFinish = DialogueEvent->OnDialogueEventFinishedNative.AddLambda([&](auto*) { Trace.Add(TEXT("dialogue.finished.native")); });
    ON_SCOPE_EXIT {
        Manager->OnTopSceneChanged.RemoveDynamic(Observer.Get(), &UHFWConsumerObserver::ObserveTop);
        Manager->OnTopSceneChangedNative.Remove(Top);
        Event->OnTransOutFinishedNative.Remove(FrameworkOut);
        Event->OnTransInFinishedNative.Remove(FrameworkIn);
        Event->OnTransInFinished.RemoveDynamic(Observer.Get(), &UHFWConsumerObserver::ObserveFrameworkIn);
        DialogueEvent->OnDialogueEventFinishedNative.Remove(DialogueFinish);
        DialogueEvent->OnDialogueEventFinished.RemoveDynamic(Observer.Get(), &UHFWConsumerObserver::ObserveDialogueFinished);
    };
    Manager->Tick(0.0f); Manager->Tick(0.0f); Outgoing->Tick(0.0f);
    TestEqual(TEXT("Clear default removes lower stack entries"), Manager->GetSceneStack().Num(), 1);
    TestEqual(TEXT("Outgoing OnExit is exactly once"), Outgoing->Exits, 1);
    TestEqual(TEXT("Lower OnExit is exactly once"), Lower->Exits, 1);
    Manager->Tick(0.0f); Incoming->Tick(0.0f);
    TestTrue(TEXT("Framework finishes after incoming transition"), Event->IsFinished());
    DialogueEvent->Processing(0.0f); DialogueEvent->Processing(0.0f);
    TestEqual(TEXT("One atomic top notification"), TopChanges, 1);
    TestTrue(TEXT("Top identity is the incoming Dialogue scene"), Manager->GetTopScene() == Incoming);
    TestEqual(TEXT("Incoming OnEnter is exactly once"), Incoming->Enters, 1);
    TestEqual(TEXT("Dialogue finish emitted exactly once"), Trace.FilterByPredicate([](const FString& S)
        { return S == TEXT("dialogue.finished.native"); }).Num(), 1);
    const TArray<FString> Expected = { TEXT("dialogue.pre"), TEXT("dialogue.start"), TEXT("lower.exit"),
        TEXT("top.dynamic"), TEXT("top.native"), TEXT("framework.out"), TEXT("outgoing.exit"),
        TEXT("framework.in.dynamic"), TEXT("framework.in.native"), TEXT("incoming.enter"),
        TEXT("dialogue.finished.dynamic"), TEXT("dialogue.finished.native") };
    TestTrue(TEXT("Consumer callback ordering is deterministic, including dynamic before native"), Trace == Expected);
    TestEqual(TEXT("Finished event remains queued until the next manager pump"), Manager->GetNumSceneEvent(), 1);
    Manager->Tick(0.0f); Manager->Tick(0.0f);
    TestEqual(TEXT("Consumer queue reaches idle after terminal-head removal"), Manager->GetNumSceneEvent(), 0);
    TestFalse(TEXT("Scene manager stops ticking at idle"), Manager->IsActorTickEnabled());
    return true;
}

IMPLEMENT_SIMPLE_AUTOMATION_TEST(FHFWConsumerQueueCacheTest,
    "Plugin.UnitTests.HorizonFramework.Consumer.Dialogue.LiveCacheAndQueueIdle", ConsumerFlags)
bool FHFWConsumerQueueCacheTest::RunTest(const FString&)
{
    HFWConsumer::FWorld World;
    if (!World.Initialize(*this)) { return false; }
    AHorizonSceneManager* Manager = World.Get()->GetSubsystem<UHorizonSceneSystem>()->GetOrCreateDefaultSceneManager();
    UHFWConsumerQueue* Queue = HFWConsumer::Queue(World.Get(), Manager);
    TStrongObjectPtr<UHFWConsumerContext> Context(NewObject<UHFWConsumerContext>());
    if (!TestNotNull(TEXT("Consumer Dialogue queue"), Queue)) { return false; }
    TestTrue(TEXT("Consumer cached request admitted"),
        Queue->EnqueueDialogueBySceneClass(Context.Get(), AHFWConsumerCachedDialogueScene::StaticClass(), false));
    HFWConsumer::Pump(Queue);
    if (!TestEqual(TEXT("Consumer queue creates pending scene event"), Manager->GetNumSceneEvent(), 1)) { return false; }
    UHorizonSceneEvent* Push = Manager->GetSceneEventList()[0];
    AHFWConsumerCachedDialogueScene* Scene = Cast<AHFWConsumerCachedDialogueScene>(Push->GetTransInScene());
    if (!TestNotNull(TEXT("Cached consumer scene"), Scene)) { return false; }
    Manager->ClearCache();
    TestTrue(TEXT("ClearCache retains pending consumer scene"), IsValid(Scene) && !Scene->IsActorBeingDestroyed());
    Manager->Tick(0.0f); Manager->Tick(0.0f); Scene->Tick(0.0f); Manager->Tick(0.0f);
    Manager->ClearCache();
    TestTrue(TEXT("ClearCache retains live stack identity"), Manager->GetTopScene() == Scene && !Scene->IsActorBeingDestroyed());
    TestTrue(TEXT("Dialogue request owns its live context association"), Scene->GetDialogueContext() == Context.Get());
    Scene->DialogueEngineComponent->OnDialogueEventListFinishedNative.Broadcast();
    if (!TestEqual(TEXT("Dialogue completion requests one Framework removal"), Manager->GetNumSceneEvent(), 1)) { return false; }
    TStrongObjectPtr<UHorizonSceneEvent> Removal(Manager->GetSceneEventList()[0]);
    Manager->Tick(0.0f); Manager->Tick(0.0f); Scene->Tick(0.0f);
    TestTrue(TEXT("Consumer removal finishes normally"), Removal->IsFinished() && !Removal->WasCancelled());
    TestEqual(TEXT("Cached consumer exits once"), Scene->Exits, 1);
    Manager->Tick(0.0f); HFWConsumer::Pump(Queue);
    TestTrue(TEXT("Dialogue queue has no pending work or active scene"), Queue->IsPendingEmpty() && !Queue->TrackedScene());
    TestFalse(TEXT("Dialogue queue stops ticking at idle"), Queue->IsComponentTickEnabled());
    TestEqual(TEXT("Framework queue is idle"), Manager->GetNumSceneEvent(), 0);
    TestNull(TEXT("Completed request clears the scene context association"), Scene->GetDialogueContext());
    TWeakObjectPtr<UHFWConsumerContext> WeakContext = Context.Get();
    Context.Reset();
    CollectGarbage(RF_NoFlags, true);
    TestFalse(TEXT("Completed request releases its context retention after caller release"), WeakContext.IsValid());
    return true;
}

IMPLEMENT_SIMPLE_AUTOMATION_TEST(FHFWConsumerWidgetIsolationTest,
    "Plugin.UnitTests.HorizonFramework.Consumer.WorldSubsystem.RequestAndCDOIsolation", ConsumerFlags)
bool FHFWConsumerWidgetIsolationTest::RunTest(const FString&)
{
    HFWConsumer::FWorld First;
    HFWConsumer::FWorld Second;
    if (!First.Initialize(*this) || !Second.Initialize(*this)) { return false; }
    UHorizonSceneSystem* FirstSystem = First.Get()->GetSubsystem<UHorizonSceneSystem>();
    UHorizonSceneSystem* SecondSystem = Second.Get()->GetSubsystem<UHorizonSceneSystem>();
    AHorizonSceneManager* FirstManager = FirstSystem->GetOrCreateSceneManagerWithName(TEXT("Consumer"));
    AHorizonSceneManager* SecondManager = SecondSystem->GetOrCreateSceneManagerWithName(TEXT("Consumer"));
    TestTrue(TEXT("Named manager identity is stable within a world"),
        FirstManager == FirstSystem->GetOrCreateSceneManagerWithName(TEXT("Consumer")));
    TestNotEqual(TEXT("Same manager name is isolated across consumer worlds"), FirstManager, SecondManager);
    const AHorizonSceneBase* BaseCDO = GetDefault<AHorizonSceneBase>();
    const AHorizonScene* VRCDO = GetDefault<AHorizonScene>();
    const auto BaseWidget = BaseCDO->WidgetClass;
    const auto VRWidget = VRCDO->WidgetClass;
    const int32 BaseZ = BaseCDO->zOrder;
    const int32 VRZ = VRCDO->zOrder;
    const FName BaseIn = const_cast<AHorizonSceneBase*>(BaseCDO)->GetTransInAnimationName();
    const FName VRIn = const_cast<AHorizonScene*>(VRCDO)->GetTransInAnimationName();
    FHorizonPushSceneEventByWidgetClassParam A;
    A.WidgetInfo.WidgetClassPath = FSoftClassPath(UUserWidget::StaticClass()->GetPathName());
    A.WidgetInfo.TransInAnimationName = TEXT("ConsumerAIn");
    A.WidgetInfo.TransOutAnimationName = TEXT("ConsumerAOut");
    A.zOrder = 17;
    FHorizonPushSceneEventByWidgetClassParam B = A;
    B.WidgetInfo.TransInAnimationName = TEXT("ConsumerBIn");
    B.WidgetInfo.TransOutAnimationName = TEXT("ConsumerBOut");
    B.zOrder = 29;
    UHorizonPushSceneEvent* FirstEvent = FirstManager->PushSceneByWidgetClassParam(A);
    UHorizonPushSceneEvent* SecondEvent = SecondManager->PushSceneByWidgetClassParam(B);
    AHorizonSceneBase* FirstScene = FirstEvent ? FirstEvent->GetTransInScene() : nullptr;
    AHorizonSceneBase* SecondScene = SecondEvent ? SecondEvent->GetTransInScene() : nullptr;
    if (!TestNotNull(TEXT("First request creates a consumer instance"), FirstScene)
        || !TestNotNull(TEXT("Second request creates a consumer instance"), SecondScene)) { return false; }
    TestNotEqual(TEXT("Requests own distinct scenes"), FirstScene, SecondScene);
    TestEqual(TEXT("First request keeps its z-order"), FirstScene->zOrder, A.zOrder);
    TestEqual(TEXT("Second request keeps its z-order"), SecondScene->zOrder, B.zOrder);
    TestEqual(TEXT("First request keeps transition identity"), FirstScene->GetTransInAnimationName(), A.WidgetInfo.TransInAnimationName);
    TestEqual(TEXT("Second request keeps transition identity"), SecondScene->GetTransInAnimationName(), B.WidgetInfo.TransInAnimationName);
    TestEqual(TEXT("Base CDO widget is unchanged"), BaseCDO->WidgetClass, BaseWidget);
    TestEqual(TEXT("VR CDO widget is unchanged"), VRCDO->WidgetClass, VRWidget);
    TestEqual(TEXT("Base CDO z-order is unchanged"), BaseCDO->zOrder, BaseZ);
    TestEqual(TEXT("VR CDO z-order is unchanged"), VRCDO->zOrder, VRZ);
    TestEqual(TEXT("Base CDO transition is unchanged"), const_cast<AHorizonSceneBase*>(BaseCDO)->GetTransInAnimationName(), BaseIn);
    TestEqual(TEXT("VR CDO transition is unchanged"), const_cast<AHorizonScene*>(VRCDO)->GetTransInAnimationName(), VRIn);
    return true;
}

#endif
