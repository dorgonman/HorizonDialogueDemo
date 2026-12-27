## Get it on Fab

[Horizon Dialogue (UI + Tween + Framework bundle) on Fab](https://www.fab.com/listings/54a27ce7-3e54-4526-bf18-e80e373ce667) — USD 49.99 (price checked 2026-12-13; see the Fab page for current pricing and licensing).

Try before you buy: this demo project plus the free NuGet editor build ([nuget.org/packages/HorizonDialogueDemo](https://www.nuget.org/packages/HorizonDialogueDemo/)) let you open the demo in the Editor. See [Run the Win64 demo](#run-the-win64-demo).

marketplace: https://www.unrealengine.com/marketplace/en-US/product/horizondialogue-plugin

[![Build Status](https://dev.azure.com/hsgame/UEHorizonPlugin/_apis/build/status/HorizonDialogue/HorizonDialogueDemo-Shipping-CI?repoName=HorizonDialogueDemo&branchName=main)](https://dev.azure.com/hsgame/UEHorizonPlugin/_build/latest?definitionId=32&repoName=HorizonDialogueDemo&branchName=main)

public feed: nuget.org  

[![nuget.org package in feed in ](https://img.shields.io/nuget/v/HorizonDialogueDemo.svg)](https://www.nuget.org/packages/HorizonDialogueDemo/)

## Run the Win64 demo

Use the demo content and Win64 Editor binaries from the same release. This walkthrough
uses the UE 5.9 demo and Horizon Dialogue 5.9.1. Skip installation if the demo already opens.

1. Install the NuGet CLI through your approved workstation setup. In Git Bash, run `bash install_game_package_from_nuget_org.sh <exact-package-version>` to stage the package without changing project binaries.
2. Inspect `Intermediate/NuGetCache/HorizonDialogueDemo.<exact-package-version>`. Run `bash install_game_package_from_nuget_org.sh <exact-package-version> --apply` to copy only the validated Win64 binary roots.
3. Open `HorizonDialogueDemo.uproject` in UE 5.9. Verify that **HorizonDialoguePlugin** is enabled under **Edit > Plugins**.

## Try both choices in Dialogue Content Preview

Start in the open demo. You can leave the game stopped. No KFG installation is needed.

1. Open **Window > Dialogue Content Preview**. In the Blueprint picker, search for
   `BP_StaticChoice` and select the asset in `/Game/DialogueAuthoring/HD0014`.
2. Press **Start**. The opening advances automatically. Wait for the two buttons.
3. Select **Take the quiet path.** Look for **A response only.** followed by
   **Both paths meet once.** The Inspector shows the selected route.
4. Press **Restart from entry**, then choose **Take the bright path.** This time
   look for **B response only.** and the same ending. Press **Stop** to release the preview.

If the sample is missing, check for `Content/DialogueAuthoring/HD0014/BP_StaticChoice.uasset`
in the demo. A plugin-only install does not include that project asset. Open the demo for
this example or select your own supported scene. Opening the tab does not generate or
save a sample. Development fixture commands are unnecessary.

**Which tool should I use?**

- **Dialogue Content Preview** runs supported native content with a neutral layout.
  Restart to pick up edits. Plain MsgSimple expects **Wait Pending Event Action** and
  **Is Dialogue Msg Text** to be off. Keep those flags if your gameplay needs them.
- **Play In Editor (PIE)** runs the game. Use it for the gameplay tutorial below,
  including original widgets, callbacks, sound and dynamic inputs.
- **Window > Native KDL import** is optional. The Win64 import workflow needs the
  approved offline KFG parser and its matching digest. It is separate from Blueprint playback.

----------------------------------------------


----------------------------------------------
              HorizonDialoguePlugin
                    5.9.1
         http://dorgon.horizon-studio.net
          	dorgonman@hotmail.com
----------------------------------------------


 The goal of this plugin is to provide a dialogue framework that can easily integrate story telling in your game using blueprint.

## Install the plugin in your own UE 5.9 project

Use one installation of **HorizonDialoguePlugin**. If it is already installed for the
engine, enable it in **Edit > Plugins** and restart when prompted. For a project-local
install, put the complete bundle at
`YourProject/Plugins/HorizonDialoguePlugin/HorizonDialoguePlugin.uplugin`.
The bundle includes HorizonUI, HorizonTween and HorizonFramework. Leave their
standalone plugins disabled to avoid duplicate modules.

Blueprint users can skip C++ setup. In a C++ project, add the runtime modules your
code uses to the appropriate dependency list in your module's `.Build.cs`. The demo uses
`HorizonDialogue`, `HorizonUI`, `HorizonTween` and `HorizonFramework`.

-----------------------
User Guide
-----------------------  

Here is basic process of creating a DialogueScene.

1. Create Dialogue Layout using UserWidget.  
  
![Design your user widget](./ScreenShot/HorizonDialogue_screenshot_8.png)  

2. Set widgets that you want to be accessed by DialogueSystem as Variable. 

![Set Is Variable](./ScreenShot/HorizonDialogue_IsVariable.png)
  
3. Create Blueprint(TestScene_BP) that extends from HorizonDialogueScene and setup defualt widgets for DialogueScene.   
  Note: The widget need set to Variable in step 2 in order to be selectable in drop-down list.

![Setup widget](./ScreenShot/HorizonDialogue_setup_widget.png)
  
4. Add Dialogue Events in TestScene_BP, like following:

![Add Dialogue Events](./ScreenShot/HorizonDialogue_screenshot_1.png)  
  
5. Push BP_TestScene using HorizonSceneManger. 

![Start DialogueScene](./ScreenShot/HorizonDialogue_start_dialogue.png)  
  

-----------------------
Technical Details
-----------------------  
Features:  
  
1. Support many DialogueEvent:  

    * WidgetEvents: CreateDialogueMsg, CreateDialogueTalkerNameAndMsg, CreateDialogueMsgWithParam, CreateDialogueMsgWithParamEx, CreateDialogueTextBlock, CreateDialogueImage2D, CreateDialogueUserWidget, CreateDialogueFlipbook, CreateDialogueChoice, CreateDialogueSetWidgetList.  
      
    * ActionEvents: CreateDialogueWaitPendingAction, CreateDialogueWaitDuration, CreateDialogueWaitClick.  
      
    * SceneEvents: CreateDialogueChangeScene, CreateDialoguePopScene, CreateDialoguePushScene.  
      
    * SoundEvents: CreateDialogueSound.  

2. Automatically widget visibility control: Target Widget will visible when DialogueEvent start and hide after finished,  

3. Every DialogueEvent has following callbacks: OnDialogueEventPreStart, OnDialogueEventStart, OnDialogueEventFinished. You can add any custom actions here.

4. Control speed of Auto process or Skip DialogueEvents.  
  
5. DialogueHistoryManager and DialogueHistoryTileView 
 
Code Modules: HorizonDialogue(Runtime), HorizonDialogueEditor(Editor), HorizonFramework(Runtime), HorizonFrameworkEditor(Editor), HorizonTween(Runtime), HorizonUI(Runtime)


Network Replicated: No  

Supported Development Platforms: Win64, Mac, Linux  

Supported Target Build Platforms: All Platforms  

Tested Platform: Win64, Android  

Documentation: https://github.com/dorgonman/HorizonDialogueDemo  

Example Project: https://github.com/dorgonman/HorizonDialogueDemo  

Important/Additional Notes:  
  
This plugin integrated functions of my other plugins, all features and codes in following plugins are included:  
  [HorizonUI](https://www.unrealengine.com/marketplace/en-US/slug/horizon-ui-plugin)  
  [HorizonTween](https://www.unrealengine.com/marketplace/en-US/slug/horizontween-plugin)  
  [HorizonFramework](https://www.unrealengine.com/marketplace/en-US/slug/horizonframework-plugin)  


-----------------------
What does your plugin do/What is the intent of your plugin  
-----------------------  

The intent of this plugin is to provide a framework that can integrate story telling feature in games.  


[DemoVideo](https://www.youtube.com/watch?v=z7MBoe3-o_M)  
[TutorialVideo](https://www.youtube.com/watch?v=hjI2RDx48yc&feature=youtu.be)

-----------------------
Contact and Support
-----------------------  

Email: dorgonman@hotmail.com

Discord: https://discord.gg/surfzAz  

-----------------------
 Version History
-----------------------  

*5.9.1

  Update to 5.9.1

  Added safe incremental cue insertion for KDL import (HD-TSK-0016).

  Added adoption of Blueprint-added dialogue groups and static-choice splits in KDL import (HD-TSK-0017).

  See docs/releases/5.9.1.md for details.

*5.9.0

  Update to 5.9.0

  See docs/releases/5.9.0.md for details.

*5.8.0

* Update to 5.8.0

*5.7.0

  Update to 5.7.0

  Update [HorizonUI](https://github.com/dorgonman/HorizonUIPluginDemo) to 5.7.0  

  Update [HorizonTween](https://github.com/dorgonman/HorizonTweenDemo) to 5.7.0  

  Update [HorizonFramework](https://github.com/dorgonman/HorizonFrameworkDemo) to 5.7.0 

*5.6.0

  Update to 5.6.0

  Update [HorizonUI](https://github.com/dorgonman/HorizonUIPluginDemo) to 5.6.0  

  Update [HorizonTween](https://github.com/dorgonman/HorizonTweenDemo) to 5.6.0  

  Update [HorizonFramework](https://github.com/dorgonman/HorizonFrameworkDemo) to 5.6.0 

*5.5.0

  Update to 5.5.0

  Update [HorizonUI](https://github.com/dorgonman/HorizonUIPluginDemo) to 5.5.0  

  Update [HorizonTween](https://github.com/dorgonman/HorizonTweenDemo) to 5.5.0  

  Update [HorizonFramework](https://github.com/dorgonman/HorizonFrameworkDemo) to 5.5.0 

*5.4.1

    Update [HorizonFramework](https://github.com/dorgonman/HorizonFrameworkDemo) to 5.4.1
        * [New] Implement Push/Change Scene by SoftClass
        * [New] Implement Push/Change Scene using UserWidget Only, without Create Scene BP Asset
        * [Optimization] include UE_INLINE_GENERATED_CPP_BY_NAME to all .cpp for increase compile time

*5.4.0

  Update to 5.4.0

  Update [HorizonUI](https://github.com/dorgonman/HorizonUIPluginDemo) to 5.4.0  

  Update [HorizonTween](https://github.com/dorgonman/HorizonTweenDemo) to 5.4.0  

  Update [HorizonFramework](https://github.com/dorgonman/HorizonFrameworkDemo) to 5.4.0 

*5.3.1

* [BugFix] Fix FHorizonDialogueEventMsgDataTable can't assign DataTable

* [BugFix] Fix MsgFromDataTable crash

* [Refactor] RawPointer to TObjectPtr


*5.3.0

  Update to 5.3.0

  Update [HorizonUI](https://github.com/dorgonman/HorizonUIPluginDemo) to 5.3.0  

  Update [HorizonTween](https://github.com/dorgonman/HorizonTweenDemo) to 5.3.0  

  Update [HorizonFramework](https://github.com/dorgonman/HorizonFrameworkDemo) to 5.3.0 


*5.2.1

* [BugFix] Fix FHorizonDialogueEventMsgDataTable can't assign DataTable

* [BugFix] Fix MsgFromDataTable crash


*5.2.0 

* [DialogueActionLibrary] Support UHorizonDialogueMsgTextBlock for Tween Widget Color Action

* [Refactor][Break][DialogueEvent] Fix AddTweenEvent param from pTweenEvent to InTweenEvent

* [DialogueHistoryTileView] Refactor and inherited from UHorizonTileView

  Update [HorizonUI](https://github.com/dorgonman/HorizonUIPluginDemo) to 5.2.0  

  Update [HorizonTween](https://github.com/dorgonman/HorizonTweenDemo) to 5.2.0  

  Update [HorizonFramework](https://github.com/dorgonman/HorizonFrameworkDemo) to 5.2.0 

*5.1.0  

* [DialogueQueueComponent] Expose member to protected so it can be modified by it's child

* AB#2647 [DialogueFunctionLibrary] ShouldStopAutoOrSkipEventOnDialogueSceneRemoved for DialogueQueueComponent

  Update [HorizonUI](https://github.com/dorgonman/HorizonUIPluginDemo) to 5.1.0  

  Update [HorizonTween](https://github.com/dorgonman/HorizonTweenDemo) to 5.1.0  

  Update [HorizonFramework](https://github.com/dorgonman/HorizonFrameworkDemo) to 5.1.0 


*5.0.1   

* [BugFix][WaitDuration] Fix WaitDuration InitProcess not breaking

* [Refactor] Check nullptr before use for some functions

  Update [HorizonUI](https://github.com/dorgonman/HorizonUIPluginDemo) to 5.0.1
    * [BugFix][HorizonDialogueMsgTextBlock] Fix MemoryLeak when parse segmentStr using FXmlFile
    * [New][DialogueMsgTextBlock] Implement SpaceDecorator and Add Tag param to Segment
    * [New][DialogueMsgTextBlock] Add BuildSegment call for Decorator class and rename BuildDecoration to BuildBlockDecoration  

*5.0.0   

* [BugFix] Should call NotifyCustomizationModuleChanged when RegisterCustomClassLayout/UnRegisterCustomClassLayout

  Update [HorizonUI](https://github.com/dorgonman/HorizonUIPluginDemo) to 5.0.0  

  Update [HorizonTween](https://github.com/dorgonman/HorizonTweenDemo) to 5.0.0  

  Update [HorizonFramework](https://github.com/dorgonman/HorizonFrameworkDemo) to 5.0.0 

*4.27.1 

* [BugFix] Fix missing category in HorizonDialogueType

* [BugFix] Fix Sonarqube bug warning

*4.27.0   

* [BugFix] potentially uninitialized local pointer variable 'pOutActor' used

* [New][Event] Implement EventName for all DialogueEventParameter Implementation

* [Refactor] Don't Add to DialogueEventImag if WidgetName is none when CreateDialogueTalkerNameAndMsgWithImage

* [New] Use FHorizonDialogueEventImageParameters for TalkWithImage and TalkWithImageSequence

* [BugFix] Crash if we promote input pin to variable for Custom SGraphNodePin

* [Performance] Implement DECLARE_HORIZONDIALOGUE_QUICK_SCOPE_CYCLE_COUNTER for performance measure

* [Submodule] Source\HorizonUI

* [BugFix] Hotfix Explicit PCH compile error

* [Optimization] Add PrivatePCHHeaderFile to .Build.cs to optimizae build speed

* [Refactor][DialogueQueue] Use DialogueScene to check if we need dequeue instead of SceneManager

* [New][HorizonDialogueQueueComponent] Use Default SceneManager

* [New][HorizonDialogueFunctionLibrary] Implement GetDialogueQueue

* [New] Implement HorizonDialogueQueueComponent with DialogueContext Support

  Update [HorizonUI](https://github.com/dorgonman/HorizonUIPluginDemo) to 4.27.0  

  Update [HorizonTween](https://github.com/dorgonman/HorizonTweenDemo) to 4.27.0  

  Update [HorizonFramework](https://github.com/dorgonman/HorizonFrameworkDemo) to 4.27.0  

*4.26.0   

* [New] Implement HorizonDialogueGraphPanelPinFactory that can show image and text in BP Nodes.  
  
* [New] Implement New DialogueEvents: HorizonDialogueEventDisplayPaper2DActor, HorizonDialogueEventDisplayPaperFlipbookActor, HorizonDialogueEventDisplaySkeletalMeshActor, HorizonDialogueEventDisplayPaperSpriteActor, HorizonDialogueEventSetActorList and HorizonDialogueEventPlayLevelSequence.

* [Refactor] Use RemoveScene instead of PopScene when DialogueEventListFinished

* [BugFix][HorizonDialogueEngine] CreateDialogueMsgWithParam should Check if UserWidget exist

* [Refactor] bAutoEvent, bSkipEvent and Implement FHorizonDialogueDelegates::OnProcessSkipEventNative

* [BugFix][HorizonDialogueEventDisplayChoice] clear ChoiceButtonList before GetWidgetFromName

* [BugFix] FHorizonDialogueDelegates::OnDialogueEventPreStartNative should be called in DialogueEventStart

* [Refactor] Don't need RestartEditor when bEnableHistory now

* [New] Implement GetTargetWidget for Dialogue Events

* [New] Implement FHorizonDialogueDelegates::OnDialogueEventFinished and FHorizonDialogueDelegates::OnChoiceButtonClickedNative

* [Refactor] Remove HorizonDialogueHistoryManager and move functions to HorizonDialogueSystem

* [New] Implement FHorizonDialogueDelegates::OnDialogueEventStartNative for all DialogueEvent

* AB#1675 AB#1109 [New][DialogueEvent] Implement TalkSequence, MsgSequence

* [Refactor][HorizonDialogueFunctionLibrary] SpawnSound should use const FHorizonDialogueEventSoundParameters

* [New] Implement and Refactor SoundSpawnMethod for Dialogue Event

* [New][HorizonDialogueEvent] Implement AddTagUnique, GetTags

* [New][HorizonDialogueEventDisplayChoice] Implement GetChoiceButtonList

* [New][HorizonDialogueEngine] Implement GetCurrentEvent

* [New][HorizonDialogueHistoryI] GetItemObject

* [BugFix][HorizonDialogueEventDisplayChoice] Fix Choice event logic for GoToEventByTag

* [New][HorizonDialogueEngine] Implement GoToEventIndex, GoToEventByTag

* [Refactor][HorizonDialogueHistoryManager] OnDialogueEventPreStart callback implementation adjust

* [Refactor] Coding style

  Update [HorizonUI](https://github.com/dorgonman/HorizonUIPluginDemo) to 4.27.0  

  Update [HorizonTween](https://github.com/dorgonman/HorizonTweenDemo) to 4.27.0  

  Update [HorizonFramework](https://github.com/dorgonman/HorizonFrameworkDemo) to 4.27.0  

*4.25.0   

  Update [HorizonUI](https://github.com/dorgonman/HorizonUIPluginDemo) to 4.25  

  Update [HorizonTween](https://github.com/dorgonman/HorizonTweenDemo) to 4.25  

  Update [HorizonFramework](https://github.com/dorgonman/HorizonFrameworkDemo) to 4.25  


*4.24.0   

  Update [HorizonUI](https://github.com/dorgonman/HorizonUIPluginDemo) to 4.24  

  Update [HorizonTween](https://github.com/dorgonman/HorizonTweenDemo) to 4.24  

  Update [HorizonFramework](https://github.com/dorgonman/HorizonFrameworkDemo) to 4.24  


*4.23.1  

        BugFix: [HorizonDialogueScene] Fix Editor crash  

*4.23.0  

        New: Update to 4.23  

        BugFix: Fix using Flipbook in UHorizonDialogueMsgTextBlock  


*4.22.0  

        NEW: First Version including core features.  
## Ark Observatory showcase scene

The product-page screenshots come from a playable showcase scene in this demo:
open `Content/Showcase/ObservationLog.umap` (`/Game/Showcase/ObservationLog`)
in the editor and press Play, or launch the project with that map. Three
scenarios are selected with the `-ArkView=` command-line argument:

- `-ArkView=observation` — two-person observation dialogue
- `-ArkView=choice` — branching choice
- `-ArkView=log` — observation log / conversation history

Example: `UnrealEditor.exe HorizonDialogueDemo.uproject /Game/Showcase/ObservationLog -game -ArkView=observation`
