# Monte Carlo for the Week 13 deck (Kang & Schafer 2007 design).
# Run from slides/week13:  Rscript run_sim.R  -> data/ks_sim.rds  (about 30 minutes on 8 cores)
library(parallel)
cores <- as.integer(Sys.getenv("SIM_CORES", "8"))
source("sim_functions.R")
RNGkind("L'Ecuyer-CMRG"); set.seed(53703)
n_grid <- c(250, 500, 1000, 2000, 4000); R <- 500
sims <- do.call(rbind, lapply(n_grid, function(n) {
  out <- mclapply(1:R, function(r) cbind(rep = r, one_rep(n)), mc.cores = cores, mc.set.seed = TRUE)
  message("done n = ", n)
  do.call(rbind, out)
}))
saveRDS(sims, "data/ks_sim.rds")
