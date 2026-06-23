using UnityEngine;
using UnityEditor;
using System.IO;

public class FogWindowEditor : ShaderGUI
{
    [System.Serializable]
    public class TranslationData
    {
        public string language;
        public string view_mapping;
        public string sky_base;
        public string sun_moon;
        public string clouds;
        public string glass_blur;
        public string cloud_layer_1;
        public string cloud_layer_2;
        public string cloud_layer_3;
        public string cloud_layer_4;

        // View Mapping
        public string _PanScale;
        public string _PanScale_tooltip;
        public string _PanScaleV;
        public string _PanScaleV_tooltip;

        // Sky Base
        public string _SkyTopColor;
        public string _SkyTopColor_tooltip;
        public string _SkyBottomColor;
        public string _SkyBottomColor_tooltip;
        public string _GroundTopColor;
        public string _GroundTopColor_tooltip;
        public string _GroundBottomColor;
        public string _GroundBottomColor_tooltip;
        public string _HorizonHeight;
        public string _HorizonHeight_tooltip;

        // Sun & Moon
        public string _SunTex;
        public string _SunTex_tooltip;
        public string _SunColor;
        public string _SunColor_tooltip;
        public string _SunDepth;
        public string _SunDepth_tooltip;
        public string _SunEmission;
        public string _SunEmission_tooltip;
        public string _SunOffset;
        public string _SunOffset_tooltip;
        public string _SunScale;
        public string _SunScale_tooltip;

        // Clouds
        public string _CloudTex;
        public string _CloudTex_tooltip;
        public string _CloudColor;
        public string _CloudColor_tooltip;
        public string _CloudDepth;
        public string _CloudDepth_tooltip;
        public string _CloudSpeed;
        public string _CloudSpeed_tooltip;
        public string _CloudOffset;
        public string _CloudOffset_tooltip;

        // Glass Blur
        public string _BlurStrength;
        public string _BlurStrength_tooltip;
        public string _BlurRadius;
        public string _BlurRadius_tooltip;
    }

    [System.Serializable]
    public class LocalizationRoot
    {
        public TranslationData en;
        public TranslationData ja;
    }

    private static int s_LanguageIndex = -1; // -1 means uninitialized
    private static LocalizationRoot s_Localization;

    private static void LoadLocalization()
    {
        if (s_Localization != null) return;

        // Try to find the localization JSON file
        string[] guids = AssetDatabase.FindAssets("FogWindowLocalization t:TextAsset");
        if (guids.Length > 0)
        {
            string path = AssetDatabase.GUIDToAssetPath(guids[0]);
            TextAsset textAsset = AssetDatabase.LoadAssetAtPath<TextAsset>(path);
            if (textAsset != null)
            {
                try
                {
                    s_Localization = JsonUtility.FromJson<LocalizationRoot>(textAsset.text);
                }
                catch (System.Exception e)
                {
                    Debug.LogError("[FogWindowEditor] Failed to parse localization JSON: " + e.Message);
                }
            }
        }

        if (s_Localization == null)
        {
            s_Localization = CreateDefaultLocalization();
        }

        if (s_LanguageIndex == -1)
        {
            s_LanguageIndex = EditorPrefs.GetInt("FogWindowEditor_Language", 0);
        }
    }

    public override void OnGUI(MaterialEditor materialEditor, MaterialProperty[] properties)
    {
        LoadLocalization();

        // Language selection bar
        EditorGUILayout.BeginHorizontal();
        GUILayout.FlexibleSpace();
        EditorGUI.BeginChangeCheck();
        s_LanguageIndex = EditorGUILayout.Popup("Language / 言語", s_LanguageIndex, new string[] { "English", "日本語" }, GUILayout.Width(200));
        if (EditorGUI.EndChangeCheck())
        {
            EditorPrefs.SetInt("FogWindowEditor_Language", s_LanguageIndex);
        }
        EditorGUILayout.EndHorizontal();

        TranslationData t = (s_LanguageIndex == 1) ? s_Localization.ja : s_Localization.en;

        EditorGUILayout.Space();

        // Section: View Mapping
        DrawSectionHeader(t.view_mapping);
        EditorGUILayout.BeginVertical("helpBox");
        DrawProperty(materialEditor, FindProperty("_PanScale", properties), t._PanScale, t._PanScale_tooltip);
        DrawProperty(materialEditor, FindProperty("_PanScaleV", properties), t._PanScaleV, t._PanScaleV_tooltip);
        EditorGUILayout.EndVertical();

        EditorGUILayout.Space();

        // Section: Sky Base
        DrawSectionHeader(t.sky_base);
        EditorGUILayout.BeginVertical("helpBox");
        DrawProperty(materialEditor, FindProperty("_SkyTopColor", properties), t._SkyTopColor, t._SkyTopColor_tooltip);
        DrawProperty(materialEditor, FindProperty("_SkyBottomColor", properties), t._SkyBottomColor, t._SkyBottomColor_tooltip);
        DrawProperty(materialEditor, FindProperty("_GroundTopColor", properties), t._GroundTopColor, t._GroundTopColor_tooltip);
        DrawProperty(materialEditor, FindProperty("_GroundBottomColor", properties), t._GroundBottomColor, t._GroundBottomColor_tooltip);
        DrawProperty(materialEditor, FindProperty("_HorizonHeight", properties), t._HorizonHeight, t._HorizonHeight_tooltip);
        EditorGUILayout.EndVertical();

        EditorGUILayout.Space();

        // Section: Sun & Moon
        DrawSectionHeader(t.sun_moon);
        EditorGUILayout.BeginVertical("helpBox");
        DrawProperty(materialEditor, FindProperty("_SunTex", properties), t._SunTex, t._SunTex_tooltip);
        DrawProperty(materialEditor, FindProperty("_SunColor", properties), t._SunColor, t._SunColor_tooltip);
        DrawProperty(materialEditor, FindProperty("_SunDepth", properties), t._SunDepth, t._SunDepth_tooltip);
        DrawProperty(materialEditor, FindProperty("_SunEmission", properties), t._SunEmission, t._SunEmission_tooltip);
        DrawProperty(materialEditor, FindProperty("_SunOffset", properties), t._SunOffset, t._SunOffset_tooltip);
        DrawProperty(materialEditor, FindProperty("_SunScale", properties), t._SunScale, t._SunScale_tooltip);
        EditorGUILayout.EndVertical();

        EditorGUILayout.Space();

        // Section: Clouds
        DrawSectionHeader(t.clouds);
        EditorGUILayout.BeginVertical("helpBox");
        DrawProperty(materialEditor, FindProperty("_CloudTex", properties), t._CloudTex, t._CloudTex_tooltip);

        DrawCloudLayer(materialEditor, properties, 1, t.cloud_layer_1, t);
        DrawCloudLayer(materialEditor, properties, 2, t.cloud_layer_2, t);
        DrawCloudLayer(materialEditor, properties, 3, t.cloud_layer_3, t);
        DrawCloudLayer(materialEditor, properties, 4, t.cloud_layer_4, t);
        EditorGUILayout.EndVertical();

        EditorGUILayout.Space();

        // Section: Glass Blur
        DrawSectionHeader(t.glass_blur);
        EditorGUILayout.BeginVertical("helpBox");
        DrawProperty(materialEditor, FindProperty("_BlurStrength", properties), t._BlurStrength, t._BlurStrength_tooltip);
        DrawProperty(materialEditor, FindProperty("_BlurRadius", properties), t._BlurRadius, t._BlurRadius_tooltip);
        EditorGUILayout.EndVertical();
        
        EditorGUILayout.Space();
    }

    private void DrawCloudLayer(MaterialEditor materialEditor, MaterialProperty[] properties, int layerIndex, string layerTitle, TranslationData t)
    {
        EditorGUILayout.Space(5);
        EditorGUILayout.LabelField(layerTitle, EditorStyles.boldLabel);
        
        EditorGUI.indentLevel++;
        DrawProperty(materialEditor, FindProperty("_Cloud" + layerIndex + "Color", properties), t._CloudColor, t._CloudColor_tooltip);
        DrawProperty(materialEditor, FindProperty("_Cloud" + layerIndex + "Depth", properties), t._CloudDepth, t._CloudDepth_tooltip);
        DrawProperty(materialEditor, FindProperty("_Cloud" + layerIndex + "Speed", properties), t._CloudSpeed, t._CloudSpeed_tooltip);
        DrawProperty(materialEditor, FindProperty("_Cloud" + layerIndex + "Offset", properties), t._CloudOffset, t._CloudOffset_tooltip);
        EditorGUI.indentLevel--;
    }

    private void DrawProperty(MaterialEditor materialEditor, MaterialProperty prop, string label, string tooltip)
    {
        if (prop == null) return;
        materialEditor.ShaderProperty(prop, new GUIContent(label, tooltip));
    }

    private void DrawSectionHeader(string text)
    {
        EditorGUILayout.LabelField(text, EditorStyles.boldLabel);
    }

    private static LocalizationRoot CreateDefaultLocalization()
    {
        LocalizationRoot root = new LocalizationRoot();
        root.en = new TranslationData();
        root.ja = new TranslationData();

        // English Defaults
        root.en.language = "Language";
        root.en.view_mapping = "View Mapping Settings";
        root.en.sky_base = "Sky & Ground Base Gradient";
        root.en.sun_moon = "Sun & Moon (Sprite Layer)";
        root.en.clouds = "Clouds (4 Layers - Shared Texture)";
        root.en.glass_blur = "Glass Blur Settings";
        root.en.cloud_layer_1 = "Cloud Layer 1 (Far)";
        root.en.cloud_layer_2 = "Cloud Layer 2";
        root.en.cloud_layer_3 = "Cloud Layer 3";
        root.en.cloud_layer_4 = "Cloud Layer 4 (Near)";
        root.en._PanScale = "Panorama Pan Scale (Horizontal)";
        root.en._PanScale_tooltip = "Sensitivity of horizontal panning. Larger values make the background move more with smaller view angle changes.";
        root.en._PanScaleV = "Panorama Pan Scale (Vertical)";
        root.en._PanScaleV_tooltip = "Sensitivity of vertical panning. Larger values make the background move more with smaller view angle changes.";
        root.en._SkyTopColor = "Sky Top Color";
        root.en._SkyTopColor_tooltip = "Color of the sky at the highest point (looking straight up).";
        root.en._SkyBottomColor = "Sky Bottom Color (Horizon)";
        root.en._SkyBottomColor_tooltip = "Color of the sky near the horizon line.";
        root.en._GroundTopColor = "Ground Top Color (Horizon)";
        root.en._GroundTopColor_tooltip = "Color of the ground near the horizon line.";
        root.en._GroundBottomColor = "Ground Bottom Color";
        root.en._GroundBottomColor_tooltip = "Color of the ground at the lowest point (looking straight down).";
        root.en._HorizonHeight = "Horizon Height";
        root.en._HorizonHeight_tooltip = "Height of the horizon boundary. Positive values raise it, negative values lower it.";
        root.en._SunTex = "Sun / Moon Texture";
        root.en._SunTex_tooltip = "Texture representing the sun or moon (transparent sprite).";
        root.en._SunColor = "Sun / Moon Tint Color";
        root.en._SunColor_tooltip = "Tint color and opacity multiplier for the sun/moon sprite.";
        root.en._SunDepth = "Sun / Moon Depth (Parallax)";
        root.en._SunDepth_tooltip = "Parallax offset multiplier for the sun/moon layer. Creates a sense of depth.";
        root.en._SunEmission = "Sun / Moon Emission";
        root.en._SunEmission_tooltip = "Additive light emission strength for the sun/moon sprite.";
        root.en._SunOffset = "Sun / Moon Position Offset";
        root.en._SunOffset_tooltip = "Starting offset position (X, Y) in azimuth/elevation space.";
        root.en._SunScale = "Sun / Moon Scale";
        root.en._SunScale_tooltip = "Size multiplier (X, Y) for the sun/moon sprite.";
        root.en._CloudTex = "Cloud Shared Texture";
        root.en._CloudTex_tooltip = "Texture used by all 4 cloud layers (must be set to Repeat wrap mode).";
        root.en._CloudColor = "Cloud Color (Tint)";
        root.en._CloudColor_tooltip = "Tint color and opacity for this cloud layer.";
        root.en._CloudDepth = "Cloud Depth (Parallax)";
        root.en._CloudDepth_tooltip = "Parallax offset multiplier for this cloud layer. Higher values feel further away.";
        root.en._CloudSpeed = "Cloud Scroll Speed";
        root.en._CloudSpeed_tooltip = "Automatic UV scrolling speed and direction over time (X, Y).";
        root.en._CloudOffset = "Cloud Position Offset";
        root.en._CloudOffset_tooltip = "Initial UV offset to sample different parts of the shared texture.";
        root.en._BlurStrength = "Frost Blur Strength";
        root.en._BlurStrength_tooltip = "Overall blur amount. 0 means clear glass, 1 means fully blurred.";
        root.en._BlurRadius = "Frost Blur Radius";
        root.en._BlurRadius_tooltip = "Maximum sample circle radius for the blur effect in angle radians.";

        // Japanese Defaults
        root.ja.language = "言語 (Language)";
        root.ja.view_mapping = "視線追従設定";
        root.ja.sky_base = "空と地面のベースグラデーション";
        root.ja.sun_moon = "太陽・月 (スプライトレイヤー)";
        root.ja.clouds = "雲レイヤー (4層・テクスチャ共有)";
        root.ja.glass_blur = "ガラスの曇り・ぼかし設定";
        root.ja.cloud_layer_1 = "雲レイヤー 1 (最奥)";
        root.ja.cloud_layer_2 = "雲レイヤー 2";
        root.ja.cloud_layer_3 = "雲レイヤー 3";
        root.ja.cloud_layer_4 = "雲レイヤー 4 (最手前)";
        root.ja._PanScale = "パノラマパン倍率 (横方向)";
        root.ja._PanScale_tooltip = "横方向の視線追従の感度。値を大きくすると少しの視角変化で大きく背景が動きます。";
        root.ja._PanScaleV = "パノラマパン倍率 (縦方向)";
        root.ja._PanScaleV_tooltip = "縦方向の視線追従の感度。値を大きくすると少しの視角変化で大きく背景が動きます。";
        root.ja._SkyTopColor = "空の最上部色";
        root.ja._SkyTopColor_tooltip = "空レイヤーの最も高い位置（見上げたとき）の色。";
        root.ja._SkyBottomColor = "地平線付近の空色";
        root.ja._SkyBottomColor_tooltip = "地平線（境界）のすぐ上側の空の色。";
        root.ja._GroundTopColor = "地平線付近の地面色";
        root.ja._GroundTopColor_tooltip = "地平線（境界）のすぐ下側の地面の色。";
        root.ja._GroundBottomColor = "地面の最下部色";
        root.ja._GroundBottomColor_tooltip = "地面レイヤーの最も低い位置（見下ろしたとき）の色。";
        root.ja._HorizonHeight = "地平線の高さ";
        root.ja._HorizonHeight_tooltip = "空と地面の境界（地平線）の高さ。正の値で上へ、負の値で下へ移動します。";
        root.ja._SunTex = "太陽・月のテクスチャ";
        root.ja._SunTex_tooltip = "太陽や月を表すテクスチャ（アルファチャンネル付きスプライト）。";
        root.ja._SunColor = "太陽・月の色 (Tint)";
        root.ja._SunColor_tooltip = "太陽・月のテクスチャに乗せる乗算色と不透明度。";
        root.ja._SunDepth = "太陽・月の視差 (奥行き)";
        root.ja._SunDepth_tooltip = "太陽・月の視差スクロール量。大きくするほど、視線に合わせて奥行きを感じるスライドが発生します。";
        root.ja._SunEmission = "太陽・月の発光強度";
        root.ja._SunEmission_tooltip = "太陽・月に適用する加算発光（エミッション）の強さ。";
        root.ja._SunOffset = "太陽・月の配置オフセット";
        root.ja._SunOffset_tooltip = "方位角・仰角空間における太陽・月の初期位置オフセット（X, Y）。";
        root.ja._SunScale = "太陽・月のスケール";
        root.ja._SunScale_tooltip = "太陽・月の表示サイズ倍率（X, Y）。";
        root.ja._CloudTex = "雲の共有テクスチャ";
        root.ja._CloudTex_tooltip = "全4層で共有して使用する雲のテクスチャ（Wrap ModeをRepeatに設定してください）。";
        root.ja._CloudColor = "雲の色 (Tint)";
        root.ja._CloudColor_tooltip = "この雲レイヤーの乗算色と不透明度。";
        root.ja._CloudDepth = "雲の視差 (奥行き)";
        root.ja._CloudDepth_tooltip = "この雲レイヤーの視差スクロール量。奥のレイヤーほど値を大きくすると自然な立体感になります。";
        root.ja._CloudSpeed = "雲のスクロール速度";
        root.ja._CloudSpeed_tooltip = "時間経過による雲の自動スクロール速度と方向（X = 横, Y = 縦）。";
        root.ja._CloudOffset = "雲の配置オフセット";
        root.ja._CloudOffset_tooltip = "同じテクスチャ内の異なる位置を使用するための初期オフセット（X, Y）。";
        root.ja._BlurStrength = "曇りガラスのブラー強度";
        root.ja._BlurStrength_tooltip = "ガラスのぼかし強さ。0にすると完全にクリアになります。";
        root.ja._BlurRadius = "曇りガラスのブラー半径";
        root.ja._BlurRadius_tooltip = "ブラー強度最大時のサンプルサークルの広さ（角度ラジアン単位）。";

        return root;
    }
}
