using UnityEngine;
using UnityEngine.UI;
using UnityEngine.EventSystems;

/// <summary>
/// AimAssistMobile: Aim assist + UI móvel gerada em runtime.
/// - Usa devBuildOnly para segurança (só roda no Editor ou em Development Build por padrão).
/// - Procura inimigos pela tag `enemyTag`.
/// - Funções: Toggle AimAssist, Toggle Sticky (grudar no alvo).
/// - UI: botão flutuante para abrir/fechar painel + botões no painel.
/// 
/// Instalação rápida:
/// - Coloque este script em um GameObject (ex: DevTools) na cena.
/// - Certifique-se de que a Main Camera esteja atribuída automaticamente (ou arraste manualmente no Inspector).
/// - Alvos de teste devem ter tag definida para `enemyTag` (padrão "Enemy").
/// - Faça uma Build de Desenvolvimento (Build Settings -> Development Build) para permitir execução se devBuildOnly = true.
/// </summary>
[DisallowMultipleComponent]
public class AimAssistMobile : MonoBehaviour
{
    [Header("Dev / Safety")]
    public bool devBuildOnly = true; // se true, só roda no Editor/Development Build

    [Header("References (opcional)")]
    public Camera aimCamera;
    public Transform eyeTransform;

    [Header("Alvo")]
    public string enemyTag = "Enemy";
    public string targetBoneName = "Head";
    public LayerMask visibilityMask = ~0;

    [Header("Configuração de mira")]
    public bool enabledInRuntime = false;
    [Range(1f, 180f)]
    public float fovDeg = 40f;
    public float maxDistance = 100f;
    public float smoothing = 8f;
    public float errorDegrees = 0f;

    [Header("Predição (projéteis)")]
    public bool predictionEnabled = false;
    public float projectileSpeed = 50f;

    [Header("Opções")]
    public bool visibilityCheck = true;
    public bool applyToCamera = true;

    [Header("Sticky Aim")]
    public bool stickToTarget = true;
    [Range(0f, 1f)]
    public float switchThreshold = 0.25f;

    // Estado interno
    Transform currentTarget = null;
    Vector3 currentAimPoint = Vector3.zero;

    // UI runtime refs
    Canvas runtimeCanvas;
    GameObject debugPanel;
    Button floatingButton;
    Button toggleAimButton;
    Text toggleAimButtonText;
    Button toggleStickyButton;
    Text toggleStickyButtonText;

    void Reset()
    {
        aimCamera = Camera.main;
    }

    void Awake()
    {
        if (aimCamera == null) aimCamera = Camera.main;
        if (eyeTransform == null && aimCamera != null) eyeTransform = aimCamera.transform;
        CreateRuntimeUI();
    }

    void Start()
    {
        // nothing extra
    }

    void Update()
    {
        if (devBuildOnly && !Debug.isDebugBuild && !Application.isEditor) return;
        if (!enabledInRuntime) return;
        if (aimCamera == null || eyeTransform == null) return;

        if (stickToTarget)
        {
            UpdateOrMaintainCurrentTarget();
            if (currentTarget != null && applyToCamera)
                RotateCameraTowards(currentAimPoint);
        }
        else
        {
            Vector3? aimPoint = FindBestTarget();
            if (aimPoint.HasValue && applyToCamera)
                RotateCameraTowards(aimPoint.Value);
            currentTarget = null;
        }
    }

    #region Targeting
    void UpdateOrMaintainCurrentTarget()
    {
        if (IsValidTarget(currentTarget, out Vector3 updatedAim))
        {
            currentAimPoint = updatedAim;
            return;
        }

        // procura novo alvo
        Transform best = null;
        float bestScore = float.MaxValue;
        GameObject[] enemies = GameObject.FindGameObjectsWithTag(enemyTag);

        foreach (var e in enemies)
        {
            if (e == null) continue;
            Transform bone = FindBoneRecursive(e.transform, targetBoneName) ?? e.transform;
            Vector3 dir = bone.position - eyeTransform.position;
            float distance = dir.magnitude;
            if (distance <= 0.0001f || distance > maxDistance) continue;

            float angle = Vector3.Angle(aimCamera.transform.forward, dir);
            if (angle > fovDeg * 0.5f) continue;

            if (visibilityCheck)
            {
                RaycastHit hit;
                Vector3 dirNorm = dir.normalized;
                if (Physics.Raycast(eyeTransform.position, dirNorm, out hit, distance + 0.01f, visibilityMask))
                {
                    if (!IsHitOnTarget(hit, e.transform))
                        continue;
                }
            }

            Vector3 aimPos = bone.position;
            if (predictionEnabled && projectileSpeed > 0f)
            {
                Rigidbody rb = e.GetComponentInChildren<Rigidbody>();
                Vector3 targetVel = rb != null ? rb.velocity : Vector3.zero;
                float timeToTarget = distance / projectileSpeed;
                aimPos += targetVel * timeToTarget;
            }

            float angleNorm = angle / (fovDeg * 0.5f);
            float distNorm = distance / maxDistance;
            float score = angleNorm * 0.7f + distNorm * 0.3f;

            if (score < bestScore)
            {
                bestScore = score;
                best = e.transform;
                currentAimPoint = aimPos;
            }
        }

        if (best != null)
        {
            if (currentTarget == null)
            {
                currentTarget = best;
                return;
            }
            else
            {
                float currentScore = EvaluateTargetScore(currentTarget);
                float candidateScore = EvaluateTargetScore(best);
                if (candidateScore < currentScore * (1f - switchThreshold))
                {
                    currentTarget = best;
                }
            }
        }
        else
        {
            currentTarget = null;
        }
    }

    Vector3? FindBestTarget()
    {
        GameObject[] enemies = GameObject.FindGameObjectsWithTag(enemyTag);
        float bestScore = float.MaxValue;
        Vector3? bestPoint = null;

        foreach (var e in enemies)
        {
            if (e == null) continue;
            Transform bone = FindBoneRecursive(e.transform, targetBoneName) ?? e.transform;
            Vector3 dir = bone.position - eyeTransform.position;
            float distance = dir.magnitude;
            if (distance <= 0.0001f || distance > maxDistance) continue;

            float angle = Vector3.Angle(aimCamera.transform.forward, dir);
            if (angle > fovDeg * 0.5f) continue;

            if (visibilityCheck)
            {
                RaycastHit hit;
                Vector3 dirNorm = dir.normalized;
                if (Physics.Raycast(eyeTransform.position, dirNorm, out hit, distance + 0.01f, visibilityMask))
                {
                    if (!IsHitOnTarget(hit, e.transform))
                        continue;
                }
            }

            Vector3 aimPos = bone.position;
            if (predictionEnabled && projectileSpeed > 0f)
            {
                Rigidbody rb = e.GetComponentInChildren<Rigidbody>();
                Vector3 targetVel = rb != null ? rb.velocity : Vector3.zero;
                float timeToTarget = distance / projectileSpeed;
                aimPos += targetVel * timeToTarget;
            }

            float angleNorm = angle / (fovDeg * 0.5f);
            float distNorm = distance / maxDistance;
            float score = angleNorm * 0.7f + distNorm * 0.3f;

            if (score < bestScore)
            {
                bestScore = score;
                bestPoint = aimPos;
            }
        }

        return bestPoint;
    }

    float EvaluateTargetScore(Transform target)
    {
        if (target == null) return float.MaxValue;
        Transform bone = FindBoneRecursive(target, targetBoneName) ?? target;
        Vector3 dir = bone.position - eyeTransform.position;
        float distance = dir.magnitude;
        if (distance <= 0.0001f || distance > maxDistance) return float.MaxValue;
        float angle = Vector3.Angle(aimCamera.transform.forward, dir);
        if (angle > fovDeg * 0.5f) return float.MaxValue;
        float angleNorm = angle / (fovDeg * 0.5f);
        float distNorm = distance / maxDistance;
        float score = angleNorm * 0.7f + distNorm * 0.3f;
        return score;
    }

    bool IsValidTarget(Transform t, out Vector3 aimPoint)
    {
        aimPoint = Vector3.zero;
        if (t == null) return false;
        if (!t.gameObject.activeInHierarchy) return false;

        Transform bone = FindBoneRecursive(t, targetBoneName) ?? t;
        Vector3 dir = bone.position - eyeTransform.position;
        float distance = dir.magnitude;
        if (distance <= 0.0001f || distance > maxDistance) return false;

        float angle = Vector3.Angle(aimCamera.transform.forward, dir);
        if (angle > fovDeg * 0.5f) return false;

        if (visibilityCheck)
        {
            RaycastHit hit;
            Vector3 dirNorm = dir.normalized;
            if (Physics.Raycast(eyeTransform.position, dirNorm, out hit, distance + 0.01f, visibilityMask))
            {
                if (!IsHitOnTarget(hit, t))
                    return false;
            }
        }

        aimPoint = bone.position;
        if (predictionEnabled && projectileSpeed > 0f)
        {
            Rigidbody rb = t.GetComponentInChildren<Rigidbody>();
            Vector3 targetVel = rb != null ? rb.velocity : Vector3.zero;
            float timeToTarget = distance / projectileSpeed;
            aimPoint += targetVel * timeToTarget;
        }

        return true;
    }

    Transform FindBoneRecursive(Transform root, string boneName)
    {
        if (string.IsNullOrEmpty(boneName)) return null;
        if (root.name.ToLower().Contains(boneName.ToLower())) return root;
        foreach (Transform c in root)
        {
            Transform r = FindBoneRecursive(c, boneName);
            if (r != null) return r;
        }
        return null;
    }

    bool IsHitOnTarget(RaycastHit hit, Transform targetRoot)
    {
        Transform t = hit.collider.transform;
        while (t != null)
        {
            if (t == targetRoot) return true;
            t = t.parent;
        }
        return false;
    }
    #endregion

    #region Camera rotation
    void RotateCameraTowards(Vector3 worldPoint)
    {
        Vector3 dir = worldPoint - eyeTransform.position;
        if (dir.sqrMagnitude < 0.0001f) return;

        Quaternion desired = Quaternion.LookRotation(dir.normalized);

        if (errorDegrees > 0f)
        {
            Vector3 jitter = Random.insideUnitSphere * (errorDegrees * 0.5f);
            Vector3 euler = desired.eulerAngles + jitter;
            desired = Quaternion.Euler(euler);
        }

        aimCamera.transform.rotation = Quaternion.Slerp(aimCamera.transform.rotation, desired, Mathf.Clamp01(smoothing * Time.deltaTime));
    }
    #endregion

    #region Public API for UI
    public void ToggleEnabled()
    {
        SetEnabled(!enabledInRuntime);
        RefreshUIButtonTexts();
    }

    public void SetEnabled(bool on)
    {
        if (devBuildOnly && !Debug.isDebugBuild && !Application.isEditor)
        {
            Debug.LogWarning("AimAssist está configurado para rodar somente em builds de desenvolvimento.");
            enabledInRuntime = false;
            return;
        }
        enabledInRuntime = on;
    }

    public void ToggleStick()
    {
        SetStick(!stickToTarget);
    }

    public void SetStick(bool on)
    {
        stickToTarget = on;
        if (!on) currentTarget = null;
        RefreshUIButtonTexts();
    }

    public Transform GetCurrentStickyTarget() => currentTarget;
    #endregion

    #region Runtime UI creation
    void CreateRuntimeUI()
    {
        // Verifica se já existe um Canvas com nome específico
        var existing = GameObject.Find("AimAssistMobileCanvas");
        if (existing != null)
        {
            runtimeCanvas = existing.GetComponent<Canvas>();
            if (runtimeCanvas == null) runtimeCanvas = existing.AddComponent<Canvas>();
        }
        else
        {
            GameObject canvasGO = new GameObject("AimAssistMobileCanvas");
            runtimeCanvas = canvasGO.AddComponent<Canvas>();
            runtimeCanvas.renderMode = RenderMode.ScreenSpaceOverlay;
            canvasGO.AddComponent<CanvasScaler>().uiScaleMode = CanvasScaler.ScaleMode.ScaleWithScreenSize;
            canvasGO.AddComponent<GraphicRaycaster>();
            DontDestroyOnLoad(canvasGO);
        }

        // EventSystem
        if (FindObjectOfType<EventSystem>() == null)
        {
            GameObject es = new GameObject("EventSystem");
            es.AddComponent<EventSystem>();
            es.AddComponent<StandaloneInputModule>();
            DontDestroyOnLoad(es);
        }

        // Floating button (abre/fecha painel)
        GameObject floatBtnGO = CreateUIButton("AimAssist_FloatBtn", runtimeCanvas.transform, "≡");
        RectTransform fRt = floatBtnGO.GetComponent<RectTransform>();
        fRt.anchorMin = new Vector2(1f, 0f);
        fRt.anchorMax = new Vector2(1f, 0f);
        fRt.pivot = new Vector2(1f, 0f);
        fRt.anchoredPosition = new Vector2(-20f, 20f);
        fRt.sizeDelta = new Vector2(64f, 64f);
        floatingButton = floatBtnGO.GetComponent<Button>();
        floatingButton.onClick.AddListener(TogglePanel);

        // Painel debug (inicialmente fechado)
        debugPanel = new GameObject("AimAssist_DebugPanel");
        debugPanel.transform.SetParent(runtimeCanvas.transform, false);
        RectTransform pRt = debugPanel.AddComponent<RectTransform>();
        pRt.anchorMin = new Vector2(0.5f, 0f);
        pRt.anchorMax = new Vector2(0.5f, 0f);
        pRt.pivot = new Vector2(0.5f, 0f);
        pRt.anchoredPosition = new Vector2(0f, 80f);
        pRt.sizeDelta = new Vector2(260f, 160f);

        Image panelImage = debugPanel.AddComponent<Image>();
        panelImage.color = new Color(0f, 0f, 0f, 0.6f);

        // Layout vertical
        VerticalLayoutGroup vlg = debugPanel.AddComponent<VerticalLayoutGroup>();
        vlg.childControlHeight = true;
        vlg.childControlWidth = true;
        vlg.childForceExpandHeight = false;
        vlg.spacing = 8f;
        vlg.padding = new RectOffset(8, 8, 8, 8);

        ContentSizeFitter csf = debugPanel.AddComponent<ContentSizeFitter>();
        csf.verticalFit = ContentSizeFitter.FitMode.PreferredSize;

        // Toggle Aim button
        GameObject btnAimGO = CreateUIButton("Btn_ToggleAim", debugPanel.transform, "Aim: OFF");
        toggleAimButton = btnAimGO.GetComponent<Button>();
        toggleAimButton.onClick.AddListener(() => { ToggleEnabled(); });
        toggleAimButtonText = btnAimGO.GetComponentInChildren<Text>();

        // Toggle Sticky button
        GameObject btnStickGO = CreateUIButton("Btn_ToggleSticky", debugPanel.transform, "Sticky: OFF");
        toggleStickyButton = btnStickGO.GetComponent<Button>();
        toggleStickyButton.onClick.AddListener(() => { ToggleStick(); });
        toggleStickyButtonText = btnStickGO.GetComponentInChildren<Text>();

        // Close panel small button
        GameObject btnCloseGO = CreateUIButton("Btn_ClosePanel", debugPanel.transform, "Fechar");
        Button closeBtn = btnCloseGO.GetComponent<Button>();
        closeBtn.onClick.AddListener(TogglePanel);

        debugPanel.SetActive(false);

        // Atualiza textos iniciais
        RefreshUIButtonTexts();
    }

    GameObject CreateUIButton(string name, Transform parent, string label)
    {
        GameObject go = new GameObject(name);
        go.transform.SetParent(parent, false);

        Image img = go.AddComponent<Image>();
        img.color = new Color(1f, 1f, 1f, 0.9f);

        Button btn = go.AddComponent<Button>();
        ColorBlock cb = btn.colors;
        cb.normalColor = new Color(0.9f, 0.9f, 0.9f);
        cb.highlightedColor = new Color(1f, 1f, 1f);
        cb.pressedColor = new Color(0.8f, 0.8f, 0.8f);
        btn.colors = cb;

        RectTransform rt = go.GetComponent<RectTransform>();
        rt.sizeDelta = new Vector2(240f, 40f);

        GameObject textGO = new GameObject("Text");
        textGO.transform.SetParent(go.transform, false);
        Text txt = textGO.AddComponent<Text>();
        txt.text = label;
        txt.alignment = TextAnchor.MiddleCenter;
        txt.color = Color.black;
        txt.font = Resources.GetBuiltinResource<Font>("Arial.ttf");
        RectTransform trt = textGO.GetComponent<RectTransform>();
        trt.anchorMin = Vector2.zero;
        trt.anchorMax = Vector2.one;
        trt.offsetMin = Vector2.zero;
        trt.offsetMax = Vector2.zero;

        return go;
    }

    void TogglePanel()
    {
        if (debugPanel == null) return;
        debugPanel.SetActive(!debugPanel.activeSelf);
    }

    void RefreshUIButtonTexts()
    {
        if (toggleAimButtonText != null) toggleAimButtonText.text = enabledInRuntime ? "Aim: ON" : "Aim: OFF";
        if (toggleStickyButtonText != null) toggleStickyButtonText.text = stickToTarget ? "Sticky: ON" : "Sticky: OFF";
    }
    #endregion
}
