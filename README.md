# Automated Iris and Pupil Segmentation Using MATLAB

## Overview

This project implements an automated, image-driven approach to iris and pupil segmentation using classical image processing techniques in MATLAB.

The system detects the pupil and outer iris boundaries from visible-light RGB eye images and generates binary segmentation masks while accounting for reflections, eyelid occlusions and irregular iris shapes.

Unlike learning-based approaches, the implementation relies on image gradients, colour information, geometric boundary estimation and morphological image processing.

## Key Features

- **Reflection Removal:** Multi-scale detection and inpainting of specular highlights and corneal window reflections.
- **Iris Localization:** Coarse sclera-aware localization using radial image gradients and boundary scoring.
- **Pupil Detection:** Accurate inner pupil boundary estimation using gradient and intensity information.
- **Flexible Iris Segmentation:** Image-driven detection of non-circular outer iris boundaries.
- **Eyelid and Eyelash Handling:** Detection of upper and lower occlusion boundaries using image gradients and chromaticity.
- **Morphological Refinement:** Smoothing and refinement of the visible iris segmentation mask.
- **Quantitative Evaluation:** Comparison of extracted pupil masks against instructor-provided ground-truth masks.

## Methodology

The segmentation pipeline consists of the following stages:

1. **Image Preprocessing:** RGB image processing and Gaussian smoothing to reduce noise and preserve useful boundary information.
2. **Reflection Inpainting:** Detection of specular highlights and window reflections followed by multi-scale Gaussian-based inpainting.
3. **Coarse Boundary Localization:** Radial gradient analysis and intensity-based scoring to estimate the iris centre and radius.
4. **Pupil Boundary Detection:** Gradient-based estimation of the pupil centre and radius.
5. **Outer Iris Boundary Detection:** Sampling of iris appearance and radial gradient analysis to estimate the actual visible limbus.
6. **Eyelid Occlusion Detection:** Horizontal smoothing, gradient analysis and constrained parabolic fitting to identify upper and lower eyelid boundaries.
7. **Mask Generation:** Construction of the visible iris region, followed by morphological opening, closing and Gaussian smoothing.
8. **Contour Extraction:** Generation of smooth outer iris and pupil contours.
9. **Segmentation Evaluation:** Extraction of pupil regions from binary iris masks and comparison with ground-truth pupil annotations.

## Evaluation Metrics

The evaluation script calculates:

| Metric | Purpose |
|---|---|
| Dice Coefficient | Measures segmentation overlap |
| Intersection over Union (IoU) | Measures region similarity |
| Precision | Measures correctness of predicted pixels |
| Recall | Measures coverage of ground-truth pixels |
| Specificity | Measures correct background classification |
| Pixel Accuracy | Measures overall pixel classification accuracy |
| Hausdorff Distance | Measures maximum boundary discrepancy |
| HD95 | Measures the 95th-percentile boundary distance |
| ASSD | Measures average symmetric surface distance |
| Centroid Error | Measures difference in pupil centre locations |
| Radius Error | Measures difference in equivalent pupil radii |

Both per-image and aggregate evaluation reports are generated.

## Output Files

The segmentation pipeline generates:

- `binary_masks/` – Binary iris segmentation masks.
- `boundary_overlays/` – Original images with detected pupil and iris contours.
- `final_segmentation_overlays/` – Final segmentation boundary overlays.
- `iris_pupil_detection_summary.csv` – Detection and segmentation status for each image.

The evaluation pipeline generates:

- `pupil_masks/` – Extracted binary pupil masks.
- `collages/` – Visual comparisons of boundary overlays, predicted masks and ground-truth masks.
- `pupil_metrics_per_image.csv` – Individual image evaluation results.
- `pupil_metrics_summary.csv` – Aggregate evaluation statistics.
- `pupil_evaluation_report.xlsx` – Excel evaluation report.
- `pupil_metrics_summary.txt` – Human-readable evaluation summary.

## Technologies Used

- MATLAB
- Image Processing Toolbox
- RGB Image Processing
- Gaussian Filtering
- Image Gradients
- Morphological Image Processing
- Fourier Domain Smoothing
- Geometric Boundary Fitting

## Requirements

- MATLAB
- Image Processing Toolbox
- Computer Vision Toolbox (optional, for labelled comparison collages using `insertText`)

## How to Run

1. Open `detect_iris_pupil_main.m` in MATLAB.
2. Set the input image directory and output directory.
3. Run the main segmentation function.
4. Check the generated binary masks and boundary overlays.
5. Open the pupil evaluation script.
6. Set the predicted iris mask, boundary overlay, ground-truth mask and output directories.
7. Run the evaluation script to generate comparison images and quantitative reports.

## Project Status

Implemented MATLAB-based iris and pupil segmentation and quantitative evaluation pipeline.

 

## Dataset and Ground Truth

The project was developed and tested on visible-light RGB eye images. (source: CASIA Iris interval)

The segmentation pipeline processes eye images to identify the pupil and iris boundaries while accounting for reflections, irregular boundary shapes and eyelid occlusions.

For quantitative pupil segmentation evaluation, instructor-provided ground-truth pupil masks are used as reference annotations. Predicted pupil masks are extracted from the generated iris masks and compared against these annotations.


## Sample Results

The repository includes sample segmentation collages demonstrating the output of the proposed image-processing pipeline.

Each result illustrates the detected iris and pupil boundaries and the segmentation output.

These examples are intended to demonstrate the pipeline's behaviour across different eye images. They should not be interpreted as a complete quantitative performance evaluation.
## Sample Segmentation Result

![Iris and Pupil Segmentation](01786_Img_71_2_1_collage.png)

## Limitations

- Segmentation performance may vary with illumination, reflections and image quality.
- Eyelid and eyelash occlusions can make parts of the iris boundary difficult to estimate.
- The current implementation uses classical image-processing techniques rather than a trained segmentation model.
- Quantitative pupil evaluation depends on the availability and quality of ground-truth annotations.

## Reproducibility

To reproduce the results:

1. Clone or download this repository.
2. Open the MATLAB scripts.
3. Configure the input image, generated-mask, ground-truth and output directory paths.
4. Run the segmentation pipeline.
5. Run the evaluation script to generate quantitative metrics and comparison collages.

Ensure MATLAB and the Image Processing Toolbox are installed before execution.

## Author's Note

This project explores classical computer vision techniques for automated iris and pupil segmentation, with an emphasis on image-driven boundary detection, occlusion handling and quantitative evaluation.

## Future Scope

- Improve segmentation under challenging lighting conditions.
- Enhance detection of partially occluded iris boundaries.
- Expand testing across larger and more diverse eye-image datasets.
- Further improve boundary accuracy and robustness.

