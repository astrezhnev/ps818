# Kang & Schafer (2007) design: Z ~ N(0, I_4); we only observe nonlinear transforms X of Z
expit <- function(x) 1 / (1 + exp(-x))
ks_draw <- function(n) {
  Z <- matrix(rnorm(4 * n), n, 4)
  pi_true <- expit(-Z[, 1] + 0.5 * Z[, 2] - 0.25 * Z[, 3] - 0.1 * Z[, 4]) # P(D = 1 | X)
  mu_true <- 210 + 27.4 * Z[, 1] + 13.7 * (Z[, 2] + Z[, 3] + Z[, 4])      # E[Y(1) | X]
  D <- rbinom(n, 1, pi_true)
  Y <- ifelse(D == 1, mu_true + rnorm(n), NA)                             # Y(1) seen only if D = 1
  X <- cbind(X1 = exp(Z[, 1] / 2), X2 = Z[, 2] / (1 + exp(Z[, 1])) + 10,
             X3 = (Z[, 1] * Z[, 3] / 25 + 0.6)^3, X4 = (Z[, 2] + Z[, 4] + 20)^2)
  list(X = X, D = D, Y = Y, mu = mu_true, pi = pi_true)
}

clip <- function(p, eps = 0.01) pmin(pmax(p, eps), 1 - eps)

# One-step / AIPW estimator of E[Y(1)] and its influence-function standard error
aipw <- function(Y, D, mu, pi) {
  phi <- mu + ifelse(D == 1, (Y - mu) / pi, 0)
  c(est = mean(phi), se = sd(phi) / sqrt(length(phi)))
}

# Nuisance fits: mu(x) = E[Y | X = x, D = 1] and pi(x) = P(D = 1 | X = x)
fit_rf <- function(X, D, Y, train, test, honesty = TRUE) {
  f_mu <- grf::regression_forest(X[train & D == 1, ], Y[train & D == 1], num.trees = 500,
                                 honesty = honesty, num.threads = 1)
  f_pi <- grf::regression_forest(X[train, ], D[train], num.trees = 500,
                                 honesty = honesty, num.threads = 1)
  list(mu = predict(f_mu, X[test, ])$predictions, pi = predict(f_pi, X[test, ])$predictions)
}

# K-fold cross-fitting: predict each fold from nuisances fit on the other K - 1 folds
cross_fit <- function(fit, X, D, Y, K = 5) {
  folds <- sample(rep(1:K, length.out = nrow(X)))
  mu <- pi <- numeric(nrow(X))
  for (k in 1:K) {
    fk <- fit(X, D, Y, folds != k, folds == k)
    mu[folds == k] <- fk$mu; pi[folds == k] <- fk$pi
  }
  list(mu = mu, pi = pi)
}

one_rep <- function(n) {
  dd <- ks_draw(n); X <- dd$X; D <- dd$D; Y <- dd$Y
  all <- rep(TRUE, n)
  # Parametric: OLS for the outcome, logit for the propensity, both linear in X (misspecified)
  mu_ols <- cbind(1, X) %*% coef(lm(Y[D == 1] ~ X[D == 1, ]))
  pi_logit <- fitted(glm(D ~ X, family = binomial))
  # Forests without sample splitting: fit on everyone, predict on everyone
  ins_h <- fit_rf(X, D, Y, all, all, honesty = TRUE)
  ins_a <- fit_rf(X, D, Y, all, all, honesty = FALSE)
  # Forests with cross-fitting
  cf <- cross_fit(fit_rf, X, D, Y)
  mu_cf <- cf$mu; pi_cf <- clip(cf$pi)
  rbind(ols_plugin       = c(est = mean(mu_ols), se = NA),
        param_aipw       = aipw(Y, D, mu_ols, clip(pi_logit)),
        rf_aipw_adaptive = aipw(Y, D, ins_a$mu, clip(ins_a$pi)),
        rf_aipw_honest   = aipw(Y, D, ins_h$mu, clip(ins_h$pi)),
        rf_plugin        = c(est = mean(mu_cf), se = NA),
        rf_ipw           = c(est = sum(ifelse(D == 1, Y / pi_cf, 0)) / sum(D / pi_cf), se = NA),
        rf_aipw_crossfit = aipw(Y, D, mu_cf, pi_cf)) |>
    as.data.frame() |> tibble::rownames_to_column("estimator") |>
    tibble::add_column(n = n,
      rmse_mu = sqrt(mean((mu_cf - dd$mu)^2)),               # ||mu_hat - mu||, cross-fit
      rmse_pi = sqrt(mean((pi_cf - dd$pi)^2)),               # ||pi_hat - pi||, cross-fit
      plugin_bias = mean(mu_cf - dd$mu),                     # first-order term
      remainder = mean((dd$pi - pi_cf) * (dd$mu - mu_cf) / pi_cf)) # R2: product of errors
}
