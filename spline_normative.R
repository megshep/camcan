library(lme4)
library(splines)
library(openxlsx)
library(ggplot2)
library(dplyr)
library(ggeffects)
library(tidyr)

data <- read.xlsx("camcan_amygdala_ROI_results.xlsx")

#defining some of the key variables for the models from the dataset
data$amy_vol <- data$Amygdala_vol_mL
data$scanner <- as.factor(data$MRI_scanner)
data$sex <- as.factor(data$sex)
data$tcv <- data$TIV_mL
data$tcv_z <- as.numeric(scale(data$tcv))
data$Age <- as.numeric(data$Age)
age <- data$Age

####before we do anything else we characterise the sample
#basic demographics for the whole sample
n_people <- n_distinct(data$Subject_ID)
n_scans  <- nrow(data)
mean(data$Age)
sd(data$Age)
range(data$Age) 
data %>% distinct(Subject_ID, sex) %>% count(sex) %>% mutate(percent = round(100 * n / sum(n), 1)) 

#include N for each of the age bins and breakdown of the sample within each age bin
data$age_bin <- cut(data$Age,
                    breaks = c(30, 41, 51, 61, 71, 80, Inf),
                    right  = FALSE,
                    labels = c("30-40", "41-50", "51-60", "61-70", "71-80", "80+"))


data %>%
  group_by(age_bin) %>%
  summarise(n_scans  = n(),
            n_people = n_distinct(Subject_ID),
            mean_age = round(mean(Age), 1),
            sd_age   = round(sd(Age), 1),
            n_sex1   = n_distinct(Subject_ID[sex == levels(sex)[1]]),
            n_sex2   = n_distinct(Subject_ID[sex == levels(sex)[2]]))

#we also need the ELE descriptives
#group level
ELS_mean <- mean(data$ELE)
ELS_sd   <- sd(data$ELE)
ELE_min <- min(data$ELE)
ELE_max <- max(data$ELE)

#and now broken down by age bin:
data %>%
  distinct(Subject_ID, age_bin, ELE) %>%
  group_by(age_bin) %>%
  summarise(n_people = n(),
            mean_ELE = round(mean(ELE), 2),
            sd_ELE   = round(sd(ELE), 2))

##########b-spline model for the group level trajectory analysis
#define the models, one without ELE at all, one with the interaction term and one without the interaction term
model_noELE <- lmer(amy_vol ~ bs(Age, knots = c(40, 50, 60, 70)) + tcv_z + sex + (1 | Subject_ID) + (1 | scanner), data = data)
model_spline <- lmer(amy_vol ~ bs(Age,knots = c(40, 50, 60, 70)) + ELE + tcv_z + sex + (1 | Subject_ID) + (1 | scanner), data = data)
model_ELS <- lmer(amy_vol ~ bs(Age,knots = c(40, 50, 60, 70)) * ELE + tcv_z + sex + (1 | Subject_ID) +(1 | scanner), data = data)
summary(model_ELS)

#test to see whether ELE shifts the height of the curve (the intercept)
anova(model_noELE, model_spline)
fixef(model_spline)["ELE"]                                  # ELE coefficient (mL per unit of ELE)
confint(model_spline, parm = "ELE", method = "profile")     # 95% CI for that coefficient (per unit)
sd(data$ELE) 


#test to see if the interaction significantly improves the models predictions for the curve (the trajectory)
anova(model_spline, model_ELS)


#############Visualisation of the population trajectories
# ELS values for the three trajectories, average, sd and high (mean±sd)
ELS_low  <- ELS_mean - ELS_sd
ELS_high <- ELS_mean + ELS_sd
plot_data <- ggpredict(model_spline,
                       terms = c("Age [30:80]", paste0("ELE [", round(ELS_low,2), ",", round(ELS_mean,2), ",", round(ELS_high,2), "]")))
plot_data$ELS <- factor(plot_data$group, levels = unique(plot_data$group),
                        labels = c("Low ELS", "Average ELS", "High ELS"))

# Generate predictions at the three ELS levels
plot_data <- ggpredict(model_spline, terms = c("Age [30:80]",paste0("ELE [0,",round(ELS_mean, 2), ",", round(ELS_high, 2),"]")))

# Label the ELS groups
plot_data$ELS <- factor(plot_data$group,levels = unique(plot_data$group),labels = c("No ELS","Average ELS","High ELS"))


##plot to help understand the relationship 
ggplot() + geom_point(data=data, aes(x= age, y = amy_vol), alpha=0.35, size =1.8) +
  geom_line(data=plot_data, aes(x=x, y= predicted, colour = ELS), linewidth = 1.2) +
  labs(x = "Age", y = "Bilateral Amygdala GM volume", colour = "ELS") +
  scale_colour_manual(values = c(
    "No ELS" = "#0072B2",
    "Average ELS" = "#009E73",
    "High ELS" = "#000000")) +
  theme_classic()

#######posh plot for the abstract
#change these three things for each hemisphere
hemi_label <- "Bilateral amygdala"
ylab       <- "Bilateral amygdala volume (mL)"
file_tag   <- "bilateral"

#define the ELE levels for the trajectories (mean - 1 sd, mean, mean + 1 sd)
ELS_low  <- ELS_mean - ELS_sd
ELS_high <- ELS_mean + ELS_sd

#check that the low and high values sit inside the observed ELE range
c(min(data$ELE), ELS_low, ELS_mean, ELS_high, max(data$ELE))

#labels for the three levels and a colourblind friendly palette
ELE_labels <- c("Low ELE", "Average ELE", "High ELE")
cols <- setNames(c("#2B7BBA", "#F6A6C1", "#B03A8C"), ELE_labels)

#generate the predicted trajectories at the three ELE levels from the interaction model
#(this lets the curves differ in both shape and height, so overlap = no difference)
pred <- ggpredict(model_ELS,
                  terms = c(paste0("Age [", floor(min(data$Age)), ":", ceiling(max(data$Age)), "]"),
                            paste0("ELE [", round(ELS_low, 2), ",", round(ELS_mean, 2), ",", round(ELS_high, 2), "]")))
pred$ELS <- factor(pred$group, levels = unique(pred$group), labels = ELE_labels)

#assign each scan to its nearest ELE level (for the colour of the dots only, the model uses ELE as continuous)
data$ELS_pt <- cut(data$ELE,
                   breaks = c(-Inf, (ELS_low + ELS_mean) / 2, (ELS_mean + ELS_high) / 2, Inf),
                   labels = ELE_labels)

#check that each group has a sensible number of scans
table(data$ELS_pt)  

#pull the test results straight from the models for the annotation
#does ELE shift the height of the curve? (intercept)
a_main <- anova(model_noELE, model_spline) 

#does ELE change the shape of the curve? (trajectory)
a_int  <- anova(model_spline, model_ELS)  
#this adds the annotation to give the output of the findings as a label on the figure itself
ann <- paste0("ELE main effect: p = ", round(a_main$`Pr(>Chisq)`[2], 2),
              "\nAge x ELE: p = ", round(a_int$`Pr(>Chisq)`[2], 2))

#plot
figA <- ggplot() +
  #95% confidence ribbons (drawn first so the dots sit on top)
  geom_ribbon(data = pred, aes(x = x, ymin = conf.low, ymax = conf.high, fill = ELS), alpha = 0.12) +
  #individual scans coloured by ELE level
  geom_point(data = data, aes(x = Age, y = amy_vol, fill = ELS_pt),
             shape = 21, colour = "grey25", stroke = 0.3, size = 2.4, alpha = 0.85) +
  #predicted trajectories
  geom_line(data = pred, aes(x = x, y = predicted, colour = ELS), linewidth = 1.2) +
  #test results on the plot
  annotate("text", x = Inf, y = Inf, label = ann, hjust = 1.05, vjust = 1.4, size = 3.4) +
  scale_colour_manual(values = cols, name = NULL) +
  scale_fill_manual(values = cols, name = NULL) +
  labs(x = "Age (years)", y = ylab, title = hemi_label) +
  theme_classic(base_size = 13) +
  theme(legend.position = "bottom",
        plot.title = element_text(face = "bold", size = 13))

print(figA)

#save (the pdf stays sharp when you assemble the panels in your other software)
ggsave(paste0("FigA_population_", file_tag, ".png"), figA, width = 6, height = 4.5, dpi = 600)


########now we're going to start looking at the individual trajectories 
####so we're going to do some normative modelling and then see if ELE explains any difference in trajectories
#define what the population reference is (the population prediction from the model without ELE)
data$pred  <- predict(model_noELE, re.form = NA)
data$resid <- data$amy_vol - data$pred

#ensure that the data is in wide format and add in additional columns for the residuals at each timepoint
wide <- data %>%
  filter(Session %in% c("P2", "P5")) %>%
  pivot_wider(id_cols = c(Subject_ID, ELE),
              names_from = Session, values_from = c(resid, Age))

#work out the z scores at each time point and the gap between them
wide <- wide %>%
  mutate(z2  = resid_P2 / sd(resid_P2, na.rm = TRUE),
         z5  = resid_P5 / sd(resid_P5, na.rm = TRUE),
         gap = Age_P5 - Age_P2)
summary(wide$gap)

#this tells us how many people have scans(and therefore, z scores) at both p2 and p3
sum(!is.na(wide$z2) & !is.na(wide$z5))

#calculating how table peoples positions are by correlating each persons z scores at each time point
#and we need to work out the stability of r (with 95% confidence intervals)
#we need to see how big 'normal misses are' e.g., how much wobble counts as 'normal'
#if r is high, people stay close to their expected position so normal wobble is small
#if r is low, people scatter widely so a big miss in unremarkable
#need confidence interval to see if the wobble is consistent (narrow CI)
r <- cor(wide$z2, wide$z5, use = "complete.obs")
cor.test(wide$z2, wide$z5)$conf.int
r

#work out the z-gain score (what 'should' p5 vole be given p2?)
#using the Zg formula: Zg = (zp5 - rxzp2)/sqrt(1-r^2)
wide$zgain <- (wide$z5 - r * wide$z2) / sqrt(1 - r^2)

#now is there an influence of ELE on unepected change? Is it related?
summary(lm(zgain ~ ELE, data = wide))
summary(lm(abs(zgain) ~ ELE, data = wide))

################plotting individual trajectories related to ELE
# Expected line and band
band <- 1.96 * sqrt(1 - r^2)

# Flag people outside the band
wide$unusual <- abs(wide$zgain) > 1.96

ggplot(wide, aes(x = z2, y = z5)) +
  # reference line: no change in z-score (identity)
  geom_abline(slope = 1, intercept = 0, colour = "grey70", linetype = "dotted") +
  # expected P5 position given P2, with +/-1.96 band
  geom_ribbon(aes(ymin = r * z2 - band, ymax = r * z2 + band),
              fill = "grey85", alpha = 0.6) +
  geom_abline(slope = r, intercept = 0, colour = "black", linewidth = 1) +
  # people, coloured by ELE; unusual changers get a black outline
  geom_point(aes(fill = ELE, colour = unusual),
             shape = 21, size = 3, stroke = 1, alpha = 0.9) +
  scale_fill_viridis_c(name = "ELE score", option = "plasma", end = 0.9) +
  scale_colour_manual(values = c("FALSE" = "white", "TRUE" = "black"),
                      guide = "none") +
  coord_equal() +
  labs(x = "z-score at P2",
       y = "z-score at P5",
       title = "Bilateral amygdala: observed vs expected change") +
  theme_classic()


##plot 2: z-gain against ELE (illustrates the actual test)
ggplot(wide, aes(x = ELE, y = zgain)) +
  geom_hline(yintercept = c(-1.96, 0, 1.96),
             linetype = c("dashed", "solid", "dashed"), colour = "grey50") +
  geom_point(alpha = 0.7, size = 2.5) +
  geom_smooth(method = "lm", colour = "#0072B2", fill = "#0072B2", alpha = 0.2) +
  labs(x = "ELE score",
       y = "Z-gain (negative = more shrinkage than expected)") +
  theme_classic()


##posh plot for abstract
#flag people whose z-gain is beyond +/-1.96 (unusual change)
wide$unusual <- abs(wide$zgain) > 1.96

figB <- ggplot(wide, aes(x = ELE, y = zgain)) +
  #reference lines: 0 = change as expected, +/-1.96 = unusual change
  geom_hline(yintercept = 0, colour = "grey60") +
  geom_hline(yintercept = c(-1.96, 1.96), linetype = "dashed", colour = "grey60") +
  #fitted line (black) with the 95% confidence band in magenta
  geom_smooth(method = "lm", colour = "black", fill = "#B03A8C", alpha = 0.25, linewidth = 1.2) +
  #each person: blue circles, unusual changers as black diamonds
  geom_point(aes(fill = unusual, shape = unusual), colour = "grey20", stroke = 0.4, size = 2.8, alpha = 0.9) +
  scale_fill_manual(values = c("FALSE" = "#2B7BBA", "TRUE" = "black"), guide = "none") +
  scale_shape_manual(values = c("FALSE" = 21, "TRUE" = 23), guide = "none") +
  labs(x = "ELE score",
       y = "Z-gain (negative = more shrinkage than expected)",
       title = hemi_label) +
  theme_classic(base_size = 13) +
  theme(plot.title = element_text(face = "bold", size = 13))

print(figB)

ggsave(paste0("FigB_zgain_", file_tag, ".png"), figB, width = 6, height = 4.5, dpi = 600)

