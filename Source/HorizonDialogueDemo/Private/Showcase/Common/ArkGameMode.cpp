#include "ArkGameMode.h"

#include "Blueprint/WidgetTree.h"
#include "Misc/CommandLine.h"
#include "Brushes/SlateRoundedBoxBrush.h"
#include "Camera/CameraActor.h"
#include "Components/Button.h"
#include "Components/CanvasPanel.h"
#include "Components/CanvasPanelSlot.h"
#include "Components/Image.h"
#include "Components/ScaleBox.h"
#include "Components/SizeBox.h"
#include "Components/TextBlock.h"
#include "Engine/Texture2D.h"
#include "EngineUtils.h"
#include "GameFramework/PlayerController.h"
#include "Rendering/DrawElements.h"
#include "Styling/CoreStyle.h"
#include "Widget/Components/HorizonDialogueMsgTextBlock.h"

namespace Ark
{
    FLinearColor Ink(const TCHAR* Hex, float Alpha = 1.f)
    {
        return FLinearColor::FromSRGBColor(FColor::FromHex(Hex)).CopyWithNewOpacity(Alpha);
    }

    const FLinearColor Gold = Ink(TEXT("C9A45C"));
    const FLinearColor Pearl = Ink(TEXT("E8E4D8"));
    const FLinearColor Cyan = Ink(TEXT("7FD4E6"));
    const FLinearColor Night = Ink(TEXT("0B1026"));
    const FLinearColor Card = Ink(TEXT("121A38"), .85f);
}

AArkGameMode::AArkGameMode()
{
    DefaultPawnClass = nullptr;
    HUDClass = nullptr;
}

void AArkGameMode::BeginPlay()
{
    Super::BeginPlay();
    APlayerController* PC = GetWorld()->GetFirstPlayerController();
    if (!PC || !PC->IsLocalController()) return;

    // A single iterator step; the old for+break form trips
    // -Wunreachable-code-loop-increment on Apple clang.
    TActorIterator<ACameraActor> Camera(GetWorld());
    if (Camera)
    {
        PC->SetViewTarget(*Camera);
    }
    UArkPanel* Panel = CreateWidget<UArkPanel>(PC, UArkPanel::StaticClass());
    Panel->AddToViewport();
    PC->SetShowMouseCursor(true);
    PC->SetInputMode(FInputModeGameAndUI().SetWidgetToFocus(Panel->TakeWidget()).SetHideCursorDuringCapture(false));
    UE_LOG(LogTemp, Display, TEXT("ARK_READY %s"), *GetWorld()->GetMapName());
}

int32 UArkChart::NativePaint(const FPaintArgs& Args, const FGeometry& Geometry, const FSlateRect& Clip,
    FSlateWindowElementList& List, int32 Layer, const FWidgetStyle& Style, bool bEnabled) const
{
    using namespace Ark;
    using V = FVector2f;
    const auto Paint = Geometry.ToPaintGeometry();
    auto Trace = [&](const TArray<V>& Points, FLinearColor Color, float Width = 1.f)
    {
        FSlateDrawElement::MakeLines(List, Layer, Paint, Points, ESlateDrawEffect::None, Color, true, Width);
    };
    auto Arc = [&](V Center, V Radius, float Start, float Sweep, FLinearColor Color, float Width = 1.f)
    {
        TArray<V> Points;
        for (int32 I = 0; I <= 160; ++I)
        {
            const float A = Start + Sweep * I / 160.f;
            Points.Add(Center + V(FMath::Cos(A) * Radius.X, FMath::Sin(A) * Radius.Y));
        }
        Trace(Points, Color, Width);
    };
    auto Star = [&](V P, float Size, FLinearColor Color)
    {
        Trace({P - V(Size,0), P + V(Size,0)}, Color, 1.5f);
        Trace({P - V(0,Size*1.45f), P + V(0,Size*1.45f)}, Color, 1.5f);
        Arc(P, V(2.4f,2.4f), 0, 2*PI, Color, 2);
    };
    auto Chain = [&](const TArray<V>& Nodes)
    {
        for (int32 I = 0; I < Nodes.Num(); ++I)
        {
            Star(Nodes[I], I % 2 ? 4 : 7, Pearl.CopyWithNewOpacity(.85f));
            if (I == 0) continue;
            const V Delta = Nodes[I] - Nodes[I-1];
            const V Unit = Delta.GetSafeNormal();
            for (float D = 9; D + 6 < Delta.Size() - 5; D += 12)
            {
                const V P = Nodes[I-1] + Unit * D;
                Trace({P,P+Unit*6}, Cyan.CopyWithNewOpacity(.46f));
            }
        }
    };
    Chain({{42,382},{151,310},{206,168},{347,214},{463,153}});
    Chain({{704,246},{795,277},{940,163},{1023,195},{1176,104},{1274,162}});
    Chain({{1530,155},{1612,222},{1742,186},{1870,328},{1815,439}});
    FString View;
    FParse::Value(FCommandLine::Get(), TEXT("ArkView="), View);
    const bool bTerminal = GetWorld()->GetMapName().EndsWith(TEXT("ArkTerminal"));
    const V Center = View == TEXT("log") ? V(1530,506) : V(960,418);
    for (float R : {255.f,266.f,315.f})
    {
        Arc(Center,V(R,R),0,2*PI,Gold.CopyWithNewOpacity(R==266 ? .44f : .18f));
    }
    for (int32 I=0; I<120; ++I)
    {
        const float A = I*PI/60;
        const V U(FMath::Cos(A), FMath::Sin(A));
        Trace({Center+U*266,Center+U*(I%5==0?279.f:270.f)},Gold.CopyWithNewOpacity(.52f));
    }
    Arc(Center,V(288,288),-.83f,1.3f,Gold.CopyWithNewOpacity(.65f),1.5f);
    Arc(Center,V(288,288),2.34f,1.3f,Gold.CopyWithNewOpacity(.65f),1.5f);
    Star(Center-V(0,266),10,Gold);
    if (bTerminal)
    {
        for (float R : {207.f,218.f,253.f})
            Arc(V(388,799),V(R,R*.21f),0,2*PI,Gold.CopyWithNewOpacity(R==218 ? 1.f : .55f),2);
    }
    else
    {
        Arc(Center,V(246,82),0,2*PI,Cyan.CopyWithNewOpacity(.34f));
        Arc(Center,V(90,247),0,2*PI,Cyan.CopyWithNewOpacity(.3f));
        const V Offset = Center - V(960,418);
        Chain({Offset+V(756,406),Offset+V(859,476),Offset+V(981,367),Offset+V(1055,396),Offset+V(1124,286)});
        Arc(Offset+V(981,367),V(26,26),0,2*PI,Gold,.9f);
        Star(Offset+V(981,367),15,Gold);
    }
    return Layer;
}

void UArkPanel::Place(UWidget* Widget, float X, float Y, float W, float H)
{
    UCanvasPanelSlot* SlotOnStage = Stage->AddChildToCanvas(Widget);
    SlotOnStage->SetPosition(FVector2D(X,Y));
    SlotOnStage->SetSize(FVector2D(W,H));
}

UTextBlock* UArkPanel::Label(const FString& Text, int32 Size, FLinearColor Color, float X, float Y,
    float W, int32 Spacing, FName Face)
{
    UTextBlock* Block = WidgetTree->ConstructWidget<UTextBlock>();
    FSlateFontInfo Font = FCoreStyle::GetDefaultFontStyle(Face,Size);
    Font.LetterSpacing = Spacing;
    Block->SetFont(Font);
    Block->SetColorAndOpacity(Color);
    Block->SetText(FText::FromString(Text));
    Block->SetVisibility(ESlateVisibility::HitTestInvisible);
    Place(Block,X,Y,W,Size*2.1f);
    return Block;
}

UButton* UArkPanel::Choice(const FString& Text, float X, float Y, float Width, bool bPrimary)
{
    using namespace Ark;
    UButton* Button = WidgetTree->ConstructWidget<UButton>();
    FButtonStyle Look;
    const FLinearColor Fill = bPrimary ? Ink(TEXT("D84A3A")) : Night;
    Look.SetNormal(FSlateRoundedBoxBrush(Fill,12.f,Gold.CopyWithNewOpacity(bPrimary?.95f:.45f),1.f));
    Look.SetHovered(FSlateRoundedBoxBrush(Fill*1.16f,12.f,Gold,2.f));
    Look.SetPressed(FSlateRoundedBoxBrush(Fill*.75f,12.f,Gold,2.f));
    Button->SetStyle(Look);
    UTextBlock* Caption = WidgetTree->ConstructWidget<UTextBlock>();
    Caption->SetFont(FCoreStyle::GetDefaultFontStyle(TEXT("Bold"),20));
    Caption->SetColorAndOpacity(Pearl);
    Caption->SetText(FText::FromString(Text));
    Button->AddChild(Caption);
    Place(Button,X,Y,Width,74);
    return Button;
}

UImage* UArkPanel::Portrait(bool bNavigator, float Center, float Top, float Height, UCanvasPanel* Crop)
{
    const TCHAR* Path = bNavigator ? TEXT("/Game/Showcase/Common/T_Navigator.T_Navigator")
                                   : TEXT("/Game/Showcase/Common/T_Engineer.T_Engineer");
    UTexture2D* Texture = LoadObject<UTexture2D>(nullptr,Path);
    UImage* Image = WidgetTree->ConstructWidget<UImage>();
    if (!ensure(Texture)) return Image;
    // The asynchronous texture resource may still report a square placeholder on the first tick.
    const float Width = Height * (bNavigator ? 1120.f / 2180.f : 1048.f / 2139.f);
    Image->SetBrushFromTexture(Texture);
    Image->SetVisibility(ESlateVisibility::HitTestInvisible);
    UCanvasPanelSlot* Frame = (Crop ? Crop : Stage.Get())->AddChildToCanvas(Image);
    Frame->SetPosition(FVector2D(Center-Width*.5f,Top));
    Frame->SetSize(FVector2D(Width,Height));
    return Image;
}

UButton* UArkPanel::Course(const FString& Title, const FString& Detail, int32 Index, float X, float Y, float Width)
{
    using namespace Ark;
    const bool bSelected = Index == 1;
    const float Height = Detail.IsEmpty() ? 96 : 136;
    const FLinearColor Fill = bSelected ? Ink(TEXT("233154")) : Ink(TEXT("101934"),.97f);
    UButton* Button = WidgetTree->ConstructWidget<UButton>();
    FButtonStyle Style;
    Style.SetNormal(FSlateRoundedBoxBrush(Fill,16.f,bSelected ? Ink(TEXT("E8C580")) : Gold,bSelected ? 3.f : 1.f));
    Style.SetHovered(FSlateRoundedBoxBrush(Ink(TEXT("293B61")),16.f,Pearl,2.f));
    Style.SetPressed(FSlateRoundedBoxBrush(Night,16.f,Gold,2.f));
    Button->SetStyle(Style);
    Place(Button,X,Y,Width,Height);
    Label(FString::Printf(TEXT("0%d"),Index),17,Gold,X+32,Y+Height/2-14,80,115,TEXT("Bold"));
    Label(Title,23,bSelected ? Ink(TEXT("F4D18A")) : Pearl,X+104,Y+(Detail.IsEmpty()?29:21),
        Width-145,5,TEXT("Bold"));
    if (!Detail.IsEmpty()) Label(Detail,19,Ink(TEXT("C5D6E4")),X+104,Y+73,Width-126);
    Label(bSelected ? TEXT("★") : TEXT("›"),22,bSelected ? Gold : Cyan,X+Width-57,Y+Height/2-19,48);
    return Button;
}


void UArkPanel::NativeOnInitialized()
{
    using namespace Ark;
    Super::NativeOnInitialized();
    SetIsFocusable(true);
    SetVisibility(ESlateVisibility::Visible);
    UScaleBox* Fit = WidgetTree->ConstructWidget<UScaleBox>();
    WidgetTree->RootWidget = Fit;
    Fit->SetStretch(EStretch::ScaleToFit);
    USizeBox* Frame = WidgetTree->ConstructWidget<USizeBox>();
    Frame->SetWidthOverride(1920);
    Frame->SetHeightOverride(1080);
    Fit->AddChild(Frame);
    Stage = WidgetTree->ConstructWidget<UCanvasPanel>();
    Frame->AddChild(Stage);
    UArkChart* Chart = CreateWidget<UArkChart>(GetOwningPlayer(),UArkChart::StaticClass());
    Chart->SetVisibility(ESlateVisibility::HitTestInvisible);
    Place(Chart,0,0,1920,1080);
    auto Box = [&](float X,float Y,float W,float H,FLinearColor Fill,float Radius=0.f,float Border=0.f)
    {
        UImage* Shape = WidgetTree->ConstructWidget<UImage>();
        Shape->SetBrush(FSlateRoundedBoxBrush(Fill,Radius,Gold,Border));
        Shape->SetVisibility(ESlateVisibility::HitTestInvisible);
        Place(Shape,X,Y,W,H);
        return Shape;
    };
    FParse::Value(FCommandLine::Get(), TEXT("ArkView="), View);
    Box(88,78,44,2,Gold);
    Message = WidgetTree->ConstructWidget<UHorizonDialogueMsgTextBlock>();
    Message->bIsRichText = true;
    Message->bIsDialogueMsgText = true;
    Message->bIsAutoNextDialogueMsgPage = false;
    Message->DialogueMsgSpeed = .027f;
    Message->ColorAndOpacity = Pearl;
    Message->Font = FCoreStyle::GetDefaultFontStyle(TEXT("Regular"),28);
    Message->LineMargin = FMargin(0,12,0,9);
    Message->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
    Label(TEXT("KANOHORIZONIA  ·  HORIZON DIALOGUE"),15,Pearl,153,64,950,240,TEXT("Medium"));
    if (View == TEXT("log"))
    {
        Box(97,145,1108,838,Ink(TEXT("101936"),.97f),24,1);
        Label(TEXT("Observation Log"),36,Pearl,160,196,860,5,TEXT("Bold"));
        Label(TEXT("SEIKYU   /   04"),15,Cyan,906,220,250,173,TEXT("Medium"));
        const TCHAR* Entries[] = {
            TEXT("Route to Seikyu is open."), TEXT("Armillary aligned. Drift within tolerance."),
            TEXT("Then we sail at first starlight."), TEXT("Logged. I'll keep the chart warm.")
        };
        for (int32 I=0; I<4; ++I)
        {
            const float Y = 290 + I*161;
            const bool bNavigator = I%2 == 0;
            Box(161,Y,977,1,Gold.CopyWithNewOpacity(.38f));
            Box(162,Y+22,116,116,Ink(TEXT("202E51")),12,1);
            UCanvasPanel* Crop = WidgetTree->ConstructWidget<UCanvasPanel>();
            Crop->SetClipping(EWidgetClipping::ClipToBoundsAlways);
            Place(Crop,166,Y+24,108,111);
            Portrait(bNavigator,bNavigator ? 47 : 44,4,bNavigator ? 620 : 608,Crop);
            Label(TEXT("★"),15,Gold,316,Y+37,48);
            Label(bNavigator ? TEXT("Navigator") : TEXT("Engineer"),19,bNavigator ? Gold : Cyan,
                354,Y+33,610,38,TEXT("Bold"));
            Label(Entries[I],23,Pearl,316,Y+80,845);
        }
        return;
    }
    const bool bChoice = View == TEXT("choice");
    if (bChoice) Box(0,112,1920,968,Night.CopyWithNewOpacity(.28f));
    Label(TEXT("UI text  ·  Tween motion  ·  Framework flow"),15,Cyan,1390,64,510,30);
    Left = Portrait(true,bChoice ? 273 : 304,119,1660);
    Right = Portrait(false,1518,115,1510);
    Box(112,713,1696,293,Ink(TEXT("101831"),.97f),24,1);
    Box(176,806,1568,1,Gold.CopyWithNewOpacity(.42f));
    Speaker = Label(TEXT("Navigator"),32,Gold,176,737,640,10,TEXT("Bold"));
    Label(TEXT("OBSERVATION LOG    /    SEIKYU"),14,Cyan,1278,758,480,185,TEXT("Medium"))
        ->SetJustification(ETextJustify::Right);
    if (bChoice)
    {
        Message->Font = FCoreStyle::GetDefaultFontStyle(TEXT("Regular"),25);
        Place(Message,178,823,1550,163);
        Box(640,225,640,110,Gold.CopyWithNewOpacity(.19f),21);
        First = Course(TEXT("Lock to Seikyu"),TEXT(""),1,647,232,626);
        Second = Course(TEXT("Follow the current"),TEXT(""),2,655,359,610);
        Third = Course(TEXT("Ask the Navigator"),TEXT(""),3,655,481,610);
    }
    else
    {
        Place(Message,178,823,1527,126);
        First = Choice(TEXT("◀"),1534,905,86,false);
        Second = Choice(TEXT("▶"),1644,905,86,false);
    }

    First->OnClicked.AddDynamic(this,&UArkPanel::ChooseFirst);
    Second->OnClicked.AddDynamic(this,&UArkPanel::ChooseSecond);
    if (Third) Third->OnClicked.AddDynamic(this,&UArkPanel::ChooseThird);
    ShowPage(0);
}

FReply UArkPanel::NativeOnKeyDown(const FGeometry& Geometry, const FKeyEvent& Event)
{
    if (!First) return Super::NativeOnKeyDown(Geometry, Event);
    const FKey Key = Event.GetKey();
    if (Key == EKeys::SpaceBar || Key == EKeys::Enter) Advance();
    else if (Key == EKeys::One) ChooseFirst();
    else if (Key == EKeys::Two) ChooseSecond();
    else if (Key == EKeys::Three && Third) ChooseThird();
    else return Super::NativeOnKeyDown(Geometry, Event);
    return FReply::Handled();
}

FReply UArkPanel::NativeOnMouseButtonDown(const FGeometry& Geometry, const FPointerEvent& Event)
{
    if (!First || Event.GetEffectingButton() != EKeys::LeftMouseButton)
        return Super::NativeOnMouseButtonDown(Geometry, Event);
    Advance();
    return FReply::Handled();
}

void UArkPanel::NativeTick(const FGeometry& Geometry, float Delta)
{
    Super::NativeTick(Geometry, Delta);
    if (!First) return;
    Age += Delta;
    for (UButton* Button : {First.Get(), Second.Get(), Third.Get()})
    {
        if (Button) Button->SetRenderTranslation(FVector2D(0,Button->IsHovered() ? -5 : 0));
    }
    const float Weight = FMath::Clamp(Age*4.f,0.f,1.f);
    const bool bNavigator = Third ? Page == 3 : Page%2 == 0;
    const float Active = bNavigator ? Weight : 1.f-Weight;
    const FLinearColor Dim(.26f,.28f,.32f,1.f);
    Left->SetColorAndOpacity(FMath::Lerp(Dim,FLinearColor::White,Active));
    Right->SetColorAndOpacity(FMath::Lerp(FLinearColor::White,Dim,Active));
    Left->SetRenderTranslation(FVector2D(0,14*(1-Active)));
    Right->SetRenderTranslation(FVector2D(0,14*Active));

}

void UArkPanel::ShowPage(int32 Index)
{
    Page = (Index+4)%4;
    Age = 0;
    const bool bNavigator = Third ? Page == 3 : Page%2 == 0;
    Speaker->SetText(FText::FromString(bNavigator ? TEXT("Navigator") : TEXT("Engineer")));
    const TCHAR* Lines[] = {
        TEXT("See that little star just east of Seikyu? It blinked twice."),
        TEXT("Twice, then a pause. The same pattern as last night."),
        TEXT("What if someone out there is waiting for an answer?"),
        TEXT("Then let’s blink back. Two short pulses, just like theirs.")
    };
    const TCHAR* Branches[] = {
        TEXT("The armillary is drifting again. Shall I lock it to Seikyu, or let it follow the current?"),
        TEXT("Locked to Seikyu. The rings are steady now."),
        TEXT("Releasing the lock. We’re following the current."),
        TEXT("Let it drift one more degree. I’ll mark the crossing.")
    };
    Message->SetTextAndRebuildDialogue(FText::FromString(Third ? Branches[Page] : Lines[Page]),true);
    Message->StartDialogue();
    UE_LOG(LogTemp,Display,TEXT("ARK_PAGE %d"),Page);
}

void UArkPanel::Advance()
{
    if (!Message->IsDialogueMsgPageEnd())
    {
        Message->SkipDialogue();
        UE_LOG(LogTemp, Display, TEXT("ARK_SKIP %d"), Page);
    }
    else if (!Third) ShowPage(Page+1);
    else if (Page != 0) ShowPage(0);
}

void UArkPanel::ChooseFirst() { ShowPage(Third ? 1 : Page-1); }
void UArkPanel::ChooseSecond() { if (Third) ShowPage(2); else Advance(); }
void UArkPanel::ChooseThird() { ShowPage(3); }
