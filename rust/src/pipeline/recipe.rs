#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct Point2D {
    pub x: f32,
    pub y: f32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
pub enum DocumentFilter {
    Original,
    BwPro,
    MagicColor,
    ShadowRemoval,
    Grayscale,
}

#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct SignaturePlacement {
    pub id: String,
    pub signature_png_path: String,
    pub center_x: f32,
    pub center_y: f32,
    pub width_ratio: f32,
    pub rotation_deg: f32,
    pub tint_argb: Option<u32>,
    pub opacity: f32,
}

#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct PageEditRecipe {
    pub source_path: String,
    pub crop_quad: Option<[Point2D; 4]>,
    pub rotation_quarters: u8,
    pub fine_angle_deg: f32,
    pub filter: DocumentFilter,
    pub brightness: f32,
    pub contrast: f32,
    pub signatures: Vec<SignaturePlacement>,
}

#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct ThumbnailJob {
    pub source_path: String,
    pub recipe: Option<PageEditRecipe>,
    pub output_path: String,
    pub max_size: u32,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn recipe_serializes_and_deserializes_cleanly() {
        let recipe = PageEditRecipe {
            source_path: "orig_1.jpg".to_string(),
            crop_quad: Some([
                Point2D { x: 0.05, y: 0.05 },
                Point2D { x: 0.95, y: 0.05 },
                Point2D { x: 0.95, y: 0.95 },
                Point2D { x: 0.05, y: 0.95 },
            ]),
            rotation_quarters: 2,
            fine_angle_deg: -1.25,
            filter: DocumentFilter::BwPro,
            brightness: 0.1,
            contrast: 1.15,
            signatures: vec![],
        };
        let encoded = serde_json::to_string(&recipe).expect("serialize recipe");
        let decoded: PageEditRecipe = serde_json::from_str(&encoded).expect("deserialize recipe");
        assert_eq!(recipe, decoded);
    }
}
